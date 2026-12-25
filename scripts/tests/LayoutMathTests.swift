// Checks LayoutMath (VideoLib/Core/LayoutMath.swift) on its own: `scripts/tests/run.sh`.

import CoreGraphics
import Compression
import Foundation
import SQLite3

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
func aired(_ season: Int, _ episode: Int, _ offset: Double) -> SeasonAiring.Episode { .init(season: season, episode: episode, day: day(offset)) }
let airing = SeasonAiring(season: 2, episodes: [aired(2, 12, 8), aired(2, 13, 15)])
expect(airing.continues(after: EpisodePlace(season: 2, episode: 10), now: today), true, "more episodes ahead")
expect(airing.continues(after: EpisodePlace(season: 2, episode: 13), now: today), false, "on the season's last episode")
expect(airing.continues(after: EpisodePlace(season: 3, episode: 1), now: today), false, "another season")
expect(airing.continues(after: EpisodePlace(season: 2, episode: 12), now: day(40)), true, "aired lately, still on its way")
expect(airing.continues(after: EpisodePlace(season: 2, episode: 12), now: day(50)), false, "aired long ago, never came")
expect(SeasonAiring(season: 2, episodes: []).continues(after: EpisodePlace(season: 2, episode: 1), now: today), false, "no schedule")

expect(airing.ends(at: EpisodePlace(season: 2, episode: 13)), true, "the season's last one")
expect(airing.ends(at: EpisodePlace(season: 2, episode: 12)), false, "one more to come")
expect(airing.ends(at: EpisodePlace(season: 3, episode: 13)), false, "another season's schedule")
expect(SeasonAiring(season: 2, episodes: []).ends(at: EpisodePlace(season: 2, episode: 6)), false, "no schedule to go by")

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

// «Скоро выйдут».
var utc = Calendar(identifier: .gregorian)
utc.timeZone = TimeZone(identifier: "UTC")!
let midnight = utc.startOfDay(for: today)
func on(_ season: Int, _ episode: Int, _ days: Int, _ name: String? = nil) -> SeasonAiring.Episode {
    .init(season: season, episode: episode, day: utc.date(byAdding: .day, value: days, to: midnight)!, name: name)
}
let coming = SeasonAiring(season: 2, episodes: [on(3, 1, 30), on(3, 2, 30), on(2, 6, 7, "Финал"), on(2, 5, 0), on(2, 4, -2), on(2, 3, -20)])
let at4 = EpisodePlace(season: 2, episode: 4)
expect(coming.upcoming(after: at4, now: today, calendar: utc).map(\.title), ["2 сезон, 5 серия", "2 сезон, 6 серия", "3 сезон, 1–2 серии"], "by day, a day's episodes together")
expect(coming.upcoming(after: at4, now: today, calendar: utc).map(\.name), [nil, "Финал", nil], "a name for a single one")
expect(coming.upcoming(after: EpisodePlace(season: 2, episode: 5), now: today, calendar: utc).first?.title, "2 сезон, 6 серия", "today's already watched")
expect(coming.late(after: EpisodePlace(season: 2, episode: 3), now: today, calendar: utc)?.title, "2 сезон, 4 серия", "aired two days ago")
expect(coming.late(after: at4, now: today, calendar: utc), nil, "nothing aired past it")
expect(SeasonAiring(season: 2, episodes: [on(2, 4, -8)]).late(after: EpisodePlace(season: 2, episode: 3), now: today, calendar: utc), nil, "aired too long ago")
expect(EpisodeRelease.grouped([on(1, 1, 0, "相棒")]).first?.name, nil, "a name nobody here reads")
let dates = utc
let december = ReleaseDay.parse("12 декабря 2026 года", calendar: dates)!
expect(dates.dateComponents([.year, .month, .day], from: december), DateComponents(year: 2026, month: 12, day: 12), "the site's date")
expect(ReleaseDay.parse("2026", calendar: dates), nil, "only a year")
func later(_ days: Int) -> Date { dates.date(byAdding: .day, value: days, to: december)! }
expect([0, 1, 4, 24].map { ReleaseDay.title(later($0), now: december, calendar: dates) }, ["Сегодня", "Завтра", "Среда, 16 декабря", "5 января 2027"], "days in words")
expect([0, 1, 2, 5, 11, 21].map { ReleaseDay.countdown(later($0), now: december, calendar: dates) }, [nil, nil, "через 2 дня", "через 5 дней", "через 11 дней", "через 21 день"], "days left")
expect([0, -1, -2, -400].map { ReleaseDay.past(later($0), now: december, calendar: dates) }, ["сегодня", "вчера", "10 декабря", "7 ноября 2025"], "days gone by")
expect([1, 3, 11, 22, 112].map { $0.counted("тайтл", "тайтла", "тайтлов") }, ["1 тайтл", "3 тайтла", "11 тайтлов", "22 тайтла", "112 тайтлов"], "how many")

// In «Смотреть»'s place once the last episode out is watched.
func note(_ season: Int, _ episode: Int, _ schedule: [EpisodePlace: Date?]) -> NextEpisodeNote {
    NextEpisodeNote(after: EpisodePlace(season: season, episode: episode), schedule: schedule, now: december, calendar: dates)
}
let ahead: [EpisodePlace: Date?] = [
    EpisodePlace(season: 1, episode: 9): later(-300), EpisodePlace(season: 2, episode: 4): later(-3), EpisodePlace(season: 2, episode: 5): later(4),
    EpisodePlace(season: 2, episode: 6): later(11), EpisodePlace(season: 3, episode: 1): later(24), EpisodePlace(season: 3, episode: 2): nil,
]
expect(note(2, 4, ahead).text, "2 сезон, 5 серия выйдет 16 декабря", "next: the nearest one with its day")
expect(note(2, 6, ahead).text, "3 сезон, 1 серия выйдет 5 января 2027", "next: a new season, another year")
expect(note(2, 3, ahead).text, "Ждём 2 сезон, 4 серию", "next: aired, not in this voice-over yet")
expect(note(2, 3, ahead).hint, "Вышла 9 декабря, в этой озвучке ещё нет", "next: when it aired")
expect(note(3, 1, ahead).text, "Ждём 3 сезон, 2 серию", "next: announced without a day")
expect(note(3, 1, ahead).hint, "Дата выхода пока неизвестна", "next: no day to give")
expect(note(3, 2, ahead).text, "Новых серий пока нет", "next: nothing past the last one")
expect(note(1, 8, [EpisodePlace(season: 1, episode: 9): later(-31)]).text, "Новых серий пока нет", "next: aired long ago, never came")
expect(note(1, 8, [EpisodePlace(season: 1, episode: 9): later(-30)]).text, "Ждём 1 сезон, 9 серию", "next: a month's wait at most")
expect([0, 1].map { note(1, 8, [EpisodePlace(season: 1, episode: 9): later($0)]).text }, ["1 сезон, 9 серия выйдет сегодня", "1 сезон, 9 серия выйдет завтра"], "next: today and tomorrow")
expect(NextEpisodeNote(after: nil, schedule: ahead, now: december, calendar: dates).text, "Новых серий пока нет", "next: an episode without a number")

// The card beside a poster.
let room = CGSize(width: 1000, height: 700), about = CGSize(width: 330, height: 300)
expect(LayoutMath.hoverCardOrigin(card: about, beside: CGRect(x: 100, y: 200, width: 150, height: 280), in: room), CGPoint(x: 264, y: 200), "right of it")
expect(LayoutMath.hoverCardOrigin(card: about, beside: CGRect(x: 800, y: 200, width: 150, height: 280), in: room), CGPoint(x: 456, y: 200), "left at the window's edge")
expect(LayoutMath.hoverCardOrigin(card: about, beside: CGRect(x: 100, y: 600, width: 150, height: 280), in: room), CGPoint(x: 264, y: 388), "kept inside the bottom")
expect(LayoutMath.hoverCardOrigin(card: about, beside: CGRect(x: 100, y: -80, width: 150, height: 280), in: room), CGPoint(x: 264, y: 12), "and the top")

// Whether an address opens the site itself.
let sitePage = "<div class=\"b-topnav__item\"></div><div class=\"b-content__inline_item\"></div>"
expect(SitePage.isTheSite(html: sitePage), true, "the site's main page")
expect(SitePage.isTheSite(html: "<h1>Sorry, you have been blocked</h1>"), false, "a block page isn't the site")
expect(SitePage.isTheSite(html: "<div class=\"b-topnav\"></div>"), false, "a menu alone isn't enough")
let signIn = "<form id=\"loginForm\" action=\"/ajax/login/\"><input name=\"login_name\"><input name=\"login_password\"></form>"
expect(SitePage.isTheSite(html: signIn), true, "the site's sign-in page, shown until one signs in")
expect(SitePage.isTheSite(html: "<form action=\"/login\"><input name=\"login_name\"></form>"), false, "someone else's sign-in form")

// A finished download's line, read back.
let line = DownloadLine("2 сезон, 5 серия · Дубляж · 1080p Ultra")
expect(line?.season, "2", "download: season")
expect(line?.episode, "5", "download: episode")
expect(line?.acting, "Дубляж", "download: voice-over")
expect(line?.quality, "1080p Ultra", "download: quality")
expect(DownloadLine("Дубляж · 720p")?.season, nil, "download: a film")
expect(DownloadLine("720p")?.acting, "", "download: a film with one unnamed voice-over")
expect(DownloadLine("1 сезон, Спецвыпуск · Дубляж · 720p"), nil, "download: an unnumbered episode isn't guessed")

// Where an episode is saved: the quality in the file's name, not on the folder.
let path = DownloadPath(title: "Ван-Пис / Большой куш", acting: "Animedia", season: "Сезон 19", episode: "Серия 816", quality: "1080p")
expect(path.folders, ["Ван-Пис : Большой куш [Animedia]", "Сезон 19"], "path: folders")
expect(path.file, "Серия 816 [1080p].mp4", "path: file")
expect(DownloadPath(title: "А", acting: "", season: "Сезон 1", episode: "Серия 1", quality: "").file, "Серия 1.mp4", "path: no quality")
let long = DownloadPath(title: String(repeating: "я", count: 300), acting: "Дубляж", season: "Сезон 1", episode: "Серия 1", quality: "720p")
expect(long.folders[0].count, 255, "path: a long title is shortened")
expect(long.folders[0].hasSuffix("... [Дубляж]"), true, "path: its voice-over stays")
expect(DownloadPath.former(title: "А", acting: "Б", season: "Сезон 1", episode: "Серия 1", quality: "720p").folders[0], "А [720p] [Б]", "path: the former folder")

expect(DownloadPath.film(title: "Кто я: начало", acting: "Дубляж", quality: "1080p"), "Кто я. начало [1080p] [Дубляж].mp4", "path: a film")
expect(DownloadPath.film(title: "А", acting: "", quality: ""), "А.mp4", "path: a film with nothing but its name")
expect(DownloadPath.quality(in: "А [1080p Ultra] [Дубляж].mp4"), "1080p Ultra", "path: the quality read back")
expect(DownloadPath.quality(in: "А [4K].mp4"), "4K", "path: 4K")
expect(DownloadPath.quality(in: "А [Дубляж].mp4"), "", "path: a voice-over isn't a quality")

// Files with no line in the history, found by their names.
let downloadsRoot = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
func put(_ path: String) {
    let url = downloadsRoot.appending(path: path, directoryHint: .notDirectory)
    try! FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try! Data().write(to: url)
}
for file in ["Дюна [720p] [Дубляж].mp4", "Дюна [1080p] [Дубляж].mp4", "Дюна [4K] [Дубляж].mp4", "Дюна [4K] [Дубляж].mp4.aria2",
             "Дюна [1080p] [LostFilm].mp4", "Дюна 2 [1080p] [Дубляж].mp4",
             "Сериал [Дубляж]/Сезон 1/Серия 1 [720p].mp4", "Сериал [Дубляж]/Сезон 1/Серия 1 [1080p].mp4",
             "Сериал [Дубляж]/Сезон 1/Серия 10 [1080p].mp4", "Сериал [Дубляж]/Сезон 1/Серия 1 [1080p] [Русские].vtt",
             "Сериал [480p] [Дубляж]/Сезон 2/Серия 1.mp4", "Сериал [LostFilm]/Сезон 1/Серия 2 [1080p].mp4"] { put(file) }
expect(DownloadSearch.film(title: "Дюна", acting: "Дубляж", in: downloadsRoot).map(\.quality), ["1080p", "720p"], "search: a film, the best first, not the unfinished one")
expect(DownloadSearch.film(title: "Дюна", acting: "", in: downloadsRoot), [], "search: another voice-over's isn't taken")
func place(_ season: Int, _ episode: Int) -> DownloadSearch.Place {
    .init(seasonId: "\(season)", episodeId: "\(episode)", season: "Сезон \(season)", episode: "Серия \(episode)")
}
let foundEpisodes = DownloadSearch.episodes([place(1, 1), place(1, 2), place(2, 1)], title: "Сериал", acting: "Дубляж", in: downloadsRoot)
expect(foundEpisodes.map { "\($0.place!.seasonId)-\($0.place!.episodeId) \($0.quality)" }, ["1-1 1080p", "1-1 720p", "2-1 480p"], "search: episodes, the former folders too")
expect(foundEpisodes.allSatisfy { FileManager.default.fileExists(atPath: $0.url.path(percentEncoded: false)) }, true, "search: where they are")
expect(DownloadSearch.film(title: "Дюна", acting: "Дубляж", in: downloadsRoot.appending(path: "нет")), [], "search: no folder")
try? FileManager.default.removeItem(at: downloadsRoot)

// The downloads folder changed: the former ones are kept, each once.
func picked(_ path: String, _ bookmark: String = "") -> DownloadFolders.Folder { .init(path: path, bookmark: Data(bookmark.utf8)) }
var folders = DownloadFolders()
folders.choose(picked("/Volumes/SSD/Кино"))
expect(folders.all.map(\.path), ["/Volumes/SSD/Кино"], "folders: the first pick, nothing former")
folders.choose(picked("/Users/a/Movies"))
expect(folders.former.map(\.path), ["/Volumes/SSD/Кино"], "folders: the one before is kept")
folders.choose(nil)
expect(folders.current, nil, "folders: back to the standard one")
expect(folders.former.map(\.path), ["/Users/a/Movies", "/Volumes/SSD/Кино"], "folders: both former, the latest first")
folders.choose(picked("/Volumes/SSD/Кино", "new"))
expect(folders.all, [picked("/Volumes/SSD/Кино", "new"), picked("/Users/a/Movies")], "folders: picked again, not twice")
folders.renew("/Users/a/Movies", bookmark: Data("fresh".utf8))
expect(folders.former, [picked("/Users/a/Movies", "fresh")], "folders: a former one's bookmark renewed")
expect(try! JSONDecoder().decode(DownloadFolders.self, from: JSONEncoder().encode(folders)), folders, "folders: kept between launches")
expect(DownloadFolders.shownPath("/Users/a/Movies/Кино", home: "/Users/a"), ["Movies", "Кино"], "folders: shown from home")
expect(DownloadFolders.shownPath("/Users/ab/Кино", home: "/Users/a"), ["Users", "ab", "Кино"], "folders: another's home")
expect(DownloadFolders.shownPath("/Volumes/SSD/Кино", home: "/Users/a"), ["SSD", "Кино"], "folders: shown from the disk")
expect(DownloadFolders.shownPath("/Users/a", home: "/Users/a"), ["Users", "a"], "folders: the home itself")

// The journal of viewings: when a report from the player is a new viewing.
func seen(_ position: Double, _ finished: Bool, hoursAgo: Double, site: Bool = false) -> ViewingRule.Last {
    .init(endedAt: today.addingTimeInterval(-hoursAgo * 3600), position: position, finished: finished, isFromSite: site)
}
func viewingStep(_ last: ViewingRule.Last?, _ position: Double, _ finished: Bool = false) -> ViewingRule.Step {
    ViewingRule.step(last: last, position: position, duration: 1400, finished: finished, now: today)
}
expect(viewingStep(nil, 5), .ignore, "viewing: just opened")
expect(viewingStep(nil, 15), .glance, "viewing: only a look, its place is kept")
expect(viewingStep(seen(600, false, hoursAgo: 1), 15), .resume, "viewing: over from the start")
expect(viewingStep(seen(1400, true, hoursAgo: 1), 15), .ignore, "viewing: watched, a look doesn't undo it")
expect(viewingStep(nil, 40), .start, "viewing: the first")
expect(viewingStep(seen(600, false, hoursAgo: 48), 620), .resume, "viewing: left partway, goes on")
expect(viewingStep(seen(600, false, hoursAgo: 1), 600), .ignore, "viewing: closed after a pause, ended when paused")
expect(viewingStep(seen(1390, false, hoursAgo: 0), 1390, true), .resume, "viewing: reached its end")
expect(viewingStep(seen(1320, true, hoursAgo: 0.01), 1390, true), .look, "viewing: the credits still running")
expect(viewingStep(seen(1400, true, hoursAgo: 0.1), 45), .start, "viewing: again from the start")
expect(viewingStep(seen(1400, true, hoursAgo: 0.1), 900), .look, "viewing: a look back at a scene")
expect(ViewingRule.place(position: 600, duration: 1400, finished: false), 600, "place: left partway")
expect(ViewingRule.place(position: 1350, duration: 1400, finished: true), ViewingRule.watched, "place: the credits")
expect(ViewingRule.place(position: 900, duration: 1400, finished: true), 900, "place: back in one already watched")
expect(ViewingRule.place(position: 1400, duration: 1400, finished: false), nil, "place: the mark taken off")
expect(ViewingRule.place(position: 0, duration: 0, finished: true), ViewingRule.watched, "place: marked, the length not known")
expect(ViewingRule.place(position: 300, duration: 0, finished: false), 300, "place: from before lengths were kept")
expect(viewingStep(seen(1400, true, hoursAgo: 30), 900), .start, "viewing: days later from the middle")
expect(viewingStep(seen(0, true, hoursAgo: 0, site: true), 45), .replace, "viewing: the site's line of today")
expect(viewingStep(seen(0, true, hoursAgo: 72, site: true), 45), .start, "viewing: the site's line of another day stays")

// The library: a mark that waited doesn't take the site back.
let (at20, at21, at19) = (EpisodePlace(season: 2, episode: 20), EpisodePlace(season: 2, episode: 21), EpisodePlace(season: 2, episode: 19))
expect(LibraryRule.isOutdated(day(-1), place: at21, site: today, sitePlace: at20), true, "library: the site is a day later")
expect(LibraryRule.isOutdated(today, place: at20, site: today, sitePlace: at21), true, "library: the same day, the site is further")
expect(LibraryRule.isOutdated(today, place: at21, site: today, sitePlace: at20), false, "library: the same day, this Mac is further")
expect(LibraryRule.isOutdated(today, place: at20, site: day(-1), sitePlace: at21), false, "library: watched here after the site")
expect(LibraryRule.isOutdated(today, place: nil, site: today, sitePlace: nil), false, "library: a film the same day")
expect(LibraryRule.isOutdated(today, place: at20, site: nil, sitePlace: nil), false, "library: the site doesn't say")
expect(LibraryRule.left("смотреть ещё 69 серий во 2 сезоне", site: at20, own: at21), "смотреть ещё 68 серий во 2 сезоне", "library: one fewer left")
expect(LibraryRule.left("смотреть ещё 1 серию", site: at20, own: at21), nil, "library: the last one watched here")
expect(LibraryRule.left(nil, site: at20, own: at19), "смотреть ещё 1 серию", "library: the site is a step ahead")
expect(LibraryRule.left(nil, site: at20, own: at20), nil, "library: the same place")
expect(LibraryRule.left(nil, site: at20, own: EpisodePlace(season: 1, episode: 3)), LibraryRule.more, "library: another season")
expect(LibraryRule.left("смотреть следующий 3 сезон", site: at20, own: at21), "смотреть следующий 3 сезон", "library: the next season stays")

// Episodes watched: only what was played or marked in the app, in its voice-over.
typealias WatchedLine = LocalWatched.Line
func at(_ season: Int, _ episode: Int) -> EpisodePlace { EpisodePlace(season: season, episode: episode) }
func seenLine(_ season: Int, _ episode: Int, _ endedAt: Double, _ finished: Bool, acting: String = "1") -> WatchedLine {
    WatchedLine(titleId: "7", season: "\(season)", episode: "\(episode)", acting: acting, endedAt: endedAt, finished: finished)
}
let actingNames = ["1": "Дубляж", "2": "Оригинал (+субтитры)"]
func isWatched(_ watched: LocalWatched, _ place: EpisodePlace?, _ voice: WatchVoice = .any, title: String? = "7", names: [String: String] = actingNames) -> Bool {
    watched.isWatched(title, place, voice: voice, names: names)
}

expect(isWatched(LocalWatched(), at(1, 1)), false, "watched: nothing played")
let ended = LocalWatched.from([seenLine(1, 5, 100, true)])
expect(isWatched(ended, at(1, 5)), true, "watched: played to the end")
expect(isWatched(ended, at(1, 4)), true, "watched: before the one last played")
expect(isWatched(ended, at(1, 6)), false, "watched: the next one isn't")
expect(isWatched(ended, at(2, 1)), false, "watched: nor the next season")
expect(isWatched(ended, at(1, 5), title: "8"), false, "watched: another title")
expect(isWatched(ended, at(1, 5), title: nil), false, "watched: the title's number not known")
expect(isWatched(ended, nil), false, "watched: the episode has no number")

let partway = LocalWatched.from([seenLine(2, 3, 100, false)])
expect(isWatched(partway, at(2, 3)), false, "watched: left partway")
expect(isWatched(partway, at(2, 2)), true, "watched: the one before it")
expect(isWatched(partway, at(1, 20)), true, "watched: the season before, whatever its episode")
expect(isWatched(partway, at(3, 1)), false, "watched: the season after")

// Which one was last is by time, not by number.
let back = LocalWatched.from([seenLine(1, 9, 100, true), seenLine(1, 3, 200, false)])
expect(back.lastPlayed["7"]?.place, at(1, 3), "watched: back to an earlier one, played last")
expect(isWatched(back, at(1, 9)), true, "watched: the later one stays ticked")
expect(isWatched(back, at(1, 5)), false, "watched: those between aren't")
expect(isWatched(back, at(1, 3)), false, "watched: the one started again")

// The site never ticks.
var siteLine = seenLine(1, 8, 300, true, acting: "")
siteLine.isFromSite = true
expect(LocalWatched.from([siteLine]), LocalWatched(), "watched: the site alone ticks nothing")
let withSite = LocalWatched.from([seenLine(1, 2, 100, true), siteLine])
expect(isWatched(withSite, at(1, 8)), false, "watched: further on the site, not ticked")
expect(isWatched(withSite, at(1, 5)), false, "watched: nor what's before it there")
expect(isWatched(withSite, at(1, 2)), true, "watched: played here all the same")

// Places from before the journal.
var placeLine = seenLine(1, 4, 0, true)
placeLine.isOnlyPlace = true
let oldPlace = LocalWatched.from([placeLine])
expect(isWatched(oldPlace, at(1, 4)), true, "watched: an old place at the end")
expect(isWatched(oldPlace, at(1, 3)), false, "watched: its time not known, so it isn't the last played")
placeLine.isPlayed = false
expect(LocalWatched.from([placeLine]), LocalWatched(), "watched: an old place, the title taken off the lists")
var kept = seenLine(1, 4, 100, true)
kept.isPlayed = false
expect(isWatched(LocalWatched.from([kept]), at(1, 4)), true, "watched: the journal's own stays when it's taken off")

// Without a number: no episode to tick.
let special = WatchedLine(titleId: "7", season: "Спецвыпуски", episode: "Фильм о съёмках", acting: "1", endedAt: 100, finished: true)
expect(LocalWatched.from([special]), LocalWatched(), "watched: a special without a number")

// Voice-overs.
let dubbed = LocalWatched.from([seenLine(1, 5, 100, true)])
expect(isWatched(dubbed, at(1, 5), .name("(Дубляж)")), true, "watched: the same voice-over, as the site writes it")
expect(isWatched(dubbed, at(1, 4), .name(" дубляж ")), true, "watched: before it, in the same voice-over")
expect(isWatched(dubbed, at(1, 5), .name("(Оригинал (+субтитры))")), false, "watched: another voice-over")
expect(isWatched(dubbed, at(1, 4), .name("(Оригинал (+субтитры))")), false, "watched: before it, in another voice-over")
expect(isWatched(dubbed, at(1, 5), .name("Оригинал"), names: [:]), true, "watched: names not known, any matches")
let both = LocalWatched.from([seenLine(1, 5, 100, true), seenLine(1, 2, 200, true, acting: "2")])
expect(isWatched(both, at(1, 5), .name("Дубляж")), true, "watched: two voice-overs, each its own")
expect(isWatched(both, at(1, 5), .name("Оригинал (+субтитры)")), false, "watched: two voice-overs, not the other's")
expect(isWatched(both, at(1, 5), .name("Дубляж"), names: ["2": "Оригинал"]), false, "watched: one name known, the unknown one doesn't match")
var named = seenLine(1, 5, 100, true, acting: "")
named.voice = "Дубляж"
expect(isWatched(LocalWatched.from([named]), at(1, 5), .name("(Дубляж)")), true, "watched: by name where the number isn't known")
expect(isWatched(LocalWatched.from([named]), at(1, 5), .name("Оригинал")), false, "watched: by name, another")
expect(LocalWatched.voiceKey("(Дубляж) "), "дубляж", "voice: brackets, spaces and case")

// Marked by hand: the ticks follow at once.
var byHand = LocalWatched()
byHand.set(true, "7", at(1, 5), acting: "1")
expect(isWatched(byHand, at(1, 5)), true, "mark: ticked")
expect(isWatched(byHand, at(1, 4)), false, "mark: only that one")
byHand.set(false, "7", at(1, 5), acting: "1")
expect(isWatched(byHand, at(1, 5)), false, "mark: taken off")
let takenOff = byHand
byHand.set(false, "7", at(1, 5), acting: "1")
expect(byHand, takenOff, "mark: taken off twice")
byHand.set(true, "7", at(1, 5), acting: "1")
expect(isWatched(byHand, at(1, 5)), true, "mark: ticked again")
var twoVoices = LocalWatched()
twoVoices.set(true, "7", at(1, 5), acting: "1")
twoVoices.set(true, "7", at(1, 5), acting: "2")
twoVoices.set(false, "7", at(1, 5), acting: "1")
expect(isWatched(twoVoices, at(1, 5)), false, "mark: taken off in every voice-over, as in the journal")
var unnumbered = LocalWatched.from([named])
unnumbered.set(false, "7", at(1, 5), acting: "2")
expect(isWatched(unnumbered, at(1, 5)), false, "mark: one of no known number goes with any voice-over")

// The same from the journal: a mark by hand ticks only its episode.
func markLine(_ episode: Int, _ endedAt: Double) -> WatchedLine {
    var line = seenLine(1, episode, endedAt, true)
    line.isByHand = true
    return line
}
func untickLine(_ episode: Int, _ endedAt: Double) -> WatchedLine {
    var line = seenLine(1, episode, endedAt, false)
    line.isByHand = true
    line.isUntick = true
    return line
}
let tenth = LocalWatched.from([markLine(10, 100)])
expect(isWatched(tenth, at(1, 10)), true, "by hand: ticked")
expect((1 ... 9).contains { isWatched(tenth, at(1, $0)) }, false, "by hand: those before it aren't")
let playedThenMarked = LocalWatched.from([seenLine(1, 5, 100, true), markLine(10, 200)])
expect((1 ... 11).filter { isWatched(playedThenMarked, at(1, $0)) }, [1, 2, 3, 4, 5, 10], "by hand: the last played stays the last played")
let markedThenPlayed = LocalWatched.from([markLine(10, 100), seenLine(1, 10, 200, false)])
expect(isWatched(markedThenPlayed, at(1, 9)), true, "by hand: then really played")

// Opened for a moment: not the last played.
var lookLine = seenLine(1, 20, 200, false)
lookLine.isOnlyPlace = true
lookLine.isLook = true
expect((1 ... 20).contains { isWatched(LocalWatched.from([lookLine]), at(1, $0)) }, false, "look: ticks nothing")
let looked = LocalWatched.from([seenLine(1, 5, 100, true), lookLine])
expect((1 ... 20).filter { isWatched(looked, at(1, $0)) }, [1, 2, 3, 4, 5], "look: the one played before it stays the last")
expect(isWatched(LocalWatched.from([seenLine(1, 5, 100, true), seenLine(1, 20, 200, false)]), at(1, 19)), true, "look: played on, it's the last")

// A tick taken off stays off.
let third = LocalWatched.from([seenLine(1, 5, 100, true), untickLine(3, 200)])
expect((1 ... 6).filter { isWatched(third, at(1, $0)) }, [1, 2, 4, 5], "untick: only that one, before the last played")
expect(isWatched(third, at(1, 3), .name("Дубляж")), false, "untick: in its voice-over too")
let playedOn = LocalWatched.from([seenLine(1, 5, 100, true), untickLine(3, 200), seenLine(1, 7, 300, true)])
expect((1 ... 7).filter { isWatched(playedOn, at(1, $0)) }, [1, 2, 4, 5, 6, 7], "untick: stays off as you go on")
expect(isWatched(LocalWatched.from([seenLine(1, 5, 100, true), untickLine(3, 200), seenLine(1, 3, 300, false)]), at(1, 3)), false, "untick: started again, not finished")
expect(isWatched(LocalWatched.from([seenLine(1, 5, 100, true), untickLine(3, 200), seenLine(1, 3, 300, true)]), at(1, 3)), true, "untick: played to the end since")
expect(isWatched(LocalWatched.from([seenLine(1, 5, 100, true), untickLine(3, 200), markLine(3, 300)]), at(1, 3)), true, "untick: marked again")
// The last played one unticked: its line stays, unfinished.
let lastOff = LocalWatched.from([seenLine(1, 5, 100, false), untickLine(5, 200)])
expect((1 ... 5).filter { isWatched(lastOff, at(1, $0)) }, [1, 2, 3, 4], "untick: the last played, those before stay")
var onPage = LocalWatched.from([seenLine(1, 5, 100, true)])
onPage.set(false, "7", at(1, 5), acting: "1")
expect(onPage, lastOff, "untick: the page shows at once what the journal will say")

// Films.
let film = WatchedLine(titleId: "9", endedAt: 100, finished: true)
expect(LocalWatched.from([film]).films, ["9"], "film: watched to the end")
expect(LocalWatched.from([film]).episodes.isEmpty, true, "film: no episodes")
expect(LocalWatched.from([WatchedLine(titleId: "9", endedAt: 100, finished: false)]).films, [], "film: left partway")
expect(LocalWatched.from([WatchedLine(titleId: "9", endedAt: 100, finished: true, isOnlyPlace: true)]).films, [], "film: only a place")
expect(ended.films, [], "film: a series isn't one")

// Premium: closed only when the site has said there's none.
func gate(_ current: PremiumGate, _ mark: PremiumMark, daysLeft: Int? = nil) -> PremiumGate {
    PremiumRule.gate(current, mark, paidUntil: daysLeft.map { PremiumRule.paidUntil(days: $0, now: today) }, now: today)
}
expect(gate(.unchecked, .days(30)), .open, "premium: signed in with it")
expect(gate(.unchecked, .absent), .missing, "premium: signed in without it")
expect(gate(.missing, .days(1)), .open, "premium: bought")
expect(gate(.missing, .absent, daysLeft: 20), .missing, "premium: still none")
expect(gate(.open, .absent), .missing, "premium: none, signed in before the check")
expect(gate(.open, .absent, daysLeft: 0), .missing, "premium: ended")
expect(gate(.open, .absent, daysLeft: 1), .missing, "premium: ends within a day")
expect(gate(.open, .absent, daysLeft: 20), .open, "premium: gone too early, the page has changed")

// Each account's own history: signing in to another swaps it, and nothing of one is left in the other's.
let shelfDb: OpaquePointer = {
    var db: OpaquePointer?
    sqlite3_open(":memory:", &db)
    return db!
}()
/// The first column of the rows, or the error.
func sql(_ sql: String, _ values: [String] = []) -> [String] {
    var statement: OpaquePointer?
    defer { sqlite3_finalize(statement) }
    guard sqlite3_prepare_v2(shelfDb, sql, -1, &statement, nil) == SQLITE_OK else { return [String(cString: sqlite3_errmsg(shelfDb))] }
    for (index, value) in values.enumerated() {
        sqlite3_bind_text(statement, Int32(index + 1), value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
    }
    var rows: [String] = []
    while true {
        switch sqlite3_step(statement) {
        case SQLITE_ROW: rows.append(sqlite3_column_text(statement, 0).map { String(cString: $0) } ?? "nil")
        case SQLITE_DONE: return rows
        default: return [String(cString: sqlite3_errmsg(shelfDb))]
        }
    }
}
func signIn(_ account: String) -> [String] {
    let steps = sql(AccountShelf.active).first.map { AccountShelf.swap(from: $0, to: account) } ?? AccountShelf.activate(account)
    return steps.flatMap { sql($0.sql, $0.accounts) }
}
func watch(_ id: String, _ title: String) -> [String] {
    sql("INSERT INTO viewings VALUES (?, ?, '/a', 'Имя', '', '56', 'Дубляж', '1', '2', NULL, 1700000000.5, 600.25, 1400.0, 0, 'player', 0)", [id, title])
        + sql("INSERT INTO select_positions VALUES (?, '56', '1', '2', NULL) ON CONFLICT (id) DO NOTHING", [title])
}
let wholeRow = "SELECT quote(id) || '|' || quote(titleId) || '|' || quote(path) || '|' || quote(name) || '|' || quote(poster) || '|' || quote(acting) || '|' || quote(voice) || '|' || quote(season) || '|' || quote(episode) || '|' || quote(startedAt) || '|' || quote(endedAt) || '|' || quote(position) || '|' || quote(duration) || '|' || quote(finished) || '|' || quote(source) || '|' || quote(isDeleted) FROM viewings ORDER BY id"
// As VideoLibApp's migrations leave them.
_ = sql("CREATE TABLE viewings (id TEXT NOT NULL PRIMARY KEY, titleId TEXT NOT NULL, path TEXT NOT NULL, name TEXT NOT NULL, poster TEXT NOT NULL, acting TEXT NOT NULL, voice TEXT NOT NULL, season TEXT NOT NULL, episode TEXT NOT NULL, startedAt REAL, endedAt REAL NOT NULL, position REAL NOT NULL, duration REAL NOT NULL, finished INTEGER NOT NULL, source TEXT NOT NULL, isDeleted INTEGER NOT NULL) STRICT")
_ = sql("CREATE TABLE select_positions (id TEXT NOT NULL PRIMARY KEY, acting TEXT NOT NULL, season TEXT, episode TEXT, subtitles TEXT) STRICT")
sqlite3_exec(shelfDb, AccountShelf.schema + AccountShelf.importSchema, nil, nil, nil)
expect(watch("a", "10") + watch("b", "20"), [], "accounts: watched before there were accounts")
let firstHistory = sql(wholeRow)
expect(firstHistory.count, 2, "accounts: its lines")
expect(signIn("1"), [], "accounts: the first one")
expect(sql(wholeRow), firstHistory, "accounts: the first one takes what was here")
expect(signIn("1"), [], "accounts: the same one again")
expect(sql(wholeRow), firstHistory, "accounts: the same one again changes nothing")
expect(signIn("2"), [], "accounts: another")
expect(sql(wholeRow) + sql("SELECT id FROM select_positions"), [], "accounts: another starts with nothing")
expect(watch("c", "10"), [], "accounts: the same title, watched by another")
expect(signIn("1"), [], "accounts: back")
expect(sql(wholeRow), firstHistory, "accounts: back, everything is as it was")
expect(sql("SELECT id FROM select_positions ORDER BY id"), ["10", "20"], "accounts: and the voice-overs chosen")
expect(sql("SELECT account || id FROM shelved_viewings"), ["2c"], "accounts: only the other's on the shelf")
// A copy of the history restored in both has the same lines.
expect(signIn("2") + watch("a", "10") + signIn("3") + signIn("2"), [], "accounts: the same line in two")
expect(sql("SELECT id FROM viewings ORDER BY id"), ["a", "c"], "accounts: each its own copy")
expect(signIn("1"), [], "accounts: back again")
expect(sql(wholeRow), firstHistory, "accounts: back again, as it was")
expect(sql(AccountShelf.active), ["1"], "accounts: one at a time")

// The history from before accounts: whose it is, by the site's list; put away until one takes it.
expect(AccountShelf.isOwn([], siteList: []), true, "unclaimed: nothing watched yet")
expect(AccountShelf.isOwn(["1", "2", "3", "4"], siteList: ["1", "2", "9"]), true, "unclaimed: half of it is in the account's list")
expect(AccountShelf.isOwn(["1", "2", "3"], siteList: []), false, "unclaimed: a new account's empty list")
expect(AccountShelf.isOwn(["1", "2", "3"], siteList: ["1", "8", "9"]), false, "unclaimed: another account's list")
_ = ["viewings", "select_positions", "shelved_viewings", "shelved_select_positions", "accounts"].map { sql("DELETE FROM \($0)") }
func putAway(for account: String) -> [String] {
    (AccountShelf.activate(AccountShelf.unclaimed) + AccountShelf.swap(from: AccountShelf.unclaimed, to: account)).flatMap { sql($0.sql, $0.accounts) }
}
expect(watch("a", "10") + watch("b", "20") + putAway(for: "2"), [], "unclaimed: signed in to another")
expect(sql(wholeRow), [], "unclaimed: another doesn't see it")
expect(sql(AccountShelf.unclaimedTitles), ["2"], "unclaimed: it's kept")
expect(sql(AccountShelf.shelvedTitles + " ORDER BY titleId"), ["10", "20"], "unclaimed: its titles, to know the owner by")
expect(watch("n", "30") + signIn("1") + watch("s", "10") + watch("p", "40"), [], "unclaimed: its owner is back")
_ = sql("UPDATE viewings SET source = 'site' WHERE id = 's'")
expect(AccountShelf.claim.flatMap { sql($0.sql, $0.accounts) }, [], "unclaimed: taken")
expect(sql("SELECT id FROM viewings ORDER BY id"), ["a", "b", "p"], "unclaimed: beside its own, the site's line gives way")
expect(sql(AccountShelf.unclaimedTitles) + sql("SELECT id FROM accounts ORDER BY id"), ["0", "1", "2"], "unclaimed: nothing left of it")
expect(signIn("2") + sql("SELECT id FROM viewings"), ["n"], "unclaimed: the other has only its own")

// The history doesn't open at launch: a damaged file is put aside whole, one that can't be used just now is left alone.
for code: Int32 in [11, 26] { expect(HistoryTrouble.needsNew(code), true, "history: damaged (\(code))") }
for code: Int32 in [5, 10, 13, 14] { expect(HistoryTrouble.needsNew(code), false, "history: busy, unreadable or no room (\(code))") }
expect(HistoryTrouble.needsNew(nil), true, "history: not SQLite's error")
let historyFolder = FileManager.default.temporaryDirectory.appending(path: "КиноЗал тест \(UUID().uuidString)", directoryHint: .isDirectory)
try FileManager.default.createDirectory(at: historyFolder, withIntermediateDirectories: true)
let historyFile = historyFolder.appending(path: "VideoLib.db")
try Data("damaged".utf8).write(to: historyFile)
try Data("journal".utf8).write(to: historyFolder.appending(path: "VideoLib.db-wal"))
let putAside = HistoryTrouble.putAside(historyFile, now: Date(timeIntervalSince1970: 1_700_000_000))
expect(putAside?.lastPathComponent, "VideoLib-broken-1700000000.db", "history: put aside under its date")
expect(try putAside.map { try String(contentsOf: $0, encoding: .utf8) }, "damaged", "history: as it was")
expect(try FileManager.default.contentsOfDirectory(atPath: historyFolder.path(percentEncoded: false)).sorted(), ["VideoLib-broken-1700000000.db", "VideoLib-broken-1700000000.db-wal"], "history: with its journal, nothing left in its place")
expect(HistoryTrouble.putAside(historyFile), nil, "history: nothing to put aside")
try FileManager.default.removeItem(at: historyFolder)

// Subtitles beside a film.
let vtt = SubtitleCues("WEBVTT\r\n\r\n00:01.000 --> 00:03.500 line:90%\r\n<i>Привет</i>\r\nмир\r\n\r\n01:00:00.000 --> 01:00:02.000\r\nПока")
expect(vtt.text(at: 0.5), nil, "subtitles: before the first")
expect(vtt.text(at: 2), "Привет\nмир", "subtitles: two lines, tags off")
expect(vtt.text(at: 3.5), nil, "subtitles: over")
expect(vtt.text(at: 3601), "Пока", "subtitles: with hours")
expect(SubtitleCues("1\n00:00:01,000 --> 00:00:02,000\nРаз\n\n2\n00:00:01,500 --> 00:00:03,000\nДва").text(at: 1.7), "Раз\nДва", "subtitles: srt, two at once")

// «История» by days.
struct Seen: HistoryItem, Equatable {
    let id: Int
    var titleId = "1"
    var season = ""
    var episode = ""
    var voiceName = ""
    let end: Date
    var hasTime = true
}
var moscow = Calendar(identifier: .gregorian)
moscow.timeZone = TimeZone(identifier: "Europe/Moscow")!
func moment(_ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date { moscow.date(from: DateComponents(year: 2026, month: month, day: day, hour: hour, minute: minute))! }
let byDays = HistoryDay.all([Seen(id: 1, end: moment(12, 9, 0, 0)), Seen(id: 2, end: moment(12, 8, 23, 59)), Seen(id: 3, end: moment(12, 8)), Seen(id: 4, end: moment(12, 1, 14))], calendar: moscow)
expect(byDays.map { $0.items.map(\.id) }, [[1], [2, 3], [4]], "history: midnight is the next day, a day keeps its order")
expect(byDays.map(\.id), [moment(12, 9), moment(12, 8), moment(12, 1)], "history: the latest day first")
expect(HistoryDay<Seen>.all([], calendar: moscow).isEmpty, true, "history: nothing")
var folds = HistoryFolds()
expect(folds.isOpen(moment(12, 8)), true, "folds: all are open at first")
folds.toggle(moment(12, 8))
expect([folds.isOpen(moment(12, 8)), folds.isOpen(moment(12, 9))], [false, true], "folds: one day")
folds.narrow(true)
expect(folds.isOpen(moment(12, 8)), true, "folds: what's found isn't hidden")
folds.toggle(moment(12, 9))
expect(folds.isOpen(moment(12, 9)), false, "folds: a day can be folded there too")
folds.narrow(true)
expect(folds.isOpen(moment(12, 9)), true, "folds: another filter, open again")
folds.narrow(false)
expect([folds.isOpen(moment(12, 8)), folds.isOpen(moment(12, 9))], [false, true], "folds: as they were before the filter")
folds.toggle(moment(12, 8))
expect(folds, HistoryFolds(), "folds: opened again")

// The episodes of a day on one line.
func seen(_ title: String, _ season: Int, _ episode: Int, _ end: Date, voice: String = "Дубляж", hasTime: Bool = true) -> Seen {
    Seen(id: episode, titleId: title, season: "\(season)", episode: "\(episode)", voiceName: voice, end: end, hasTime: hasTime)
}
func entries(_ items: [Seen]) -> [HistoryEntry<Seen>] { HistoryDay.all(items, calendar: moscow).flatMap(HistoryEntry.all) }
let dayEntries = entries([seen("1", 19, 834, moment(12, 8, 21, 31)), Seen(id: 5, titleId: "2", end: moment(12, 8, 18)), seen("1", 19, 833, moment(12, 8, 14, 52)), seen("1", 19, 832, moment(12, 7, 23, 50))])
expect(dayEntries.map { $0.items.map(\.id) }, [[833, 834], [5], [832]], "entries: a series once a day, though a film was between; another day apart")
expect(dayEntries.map(\.isGroup), [true, false, false], "entries: one episode is a line of its own")
expect(dayEntries[0].text, "19 сезон, серии 833–834 · Дубляж", "entries: a run of episodes")
expect(dayEntries[0].facts(moscow), "2 серии · 14:52–21:31", "entries: from when to when")
expect(Set(dayEntries.map(\.id)).count, 3, "entries: told apart")
expect(entries([seen("1", 1, 2, moment(12, 8)), seen("1", 1, 1, moment(12, 8), hasTime: false)])[0].facts(moscow), "2 серии", "entries: no time when one isn't known")
expect(entries([seen("1", 1, 3, moment(12, 8), hasTime: false), seen("1", 1, 1, moment(12, 8), hasTime: false), seen("1", 1, 2, moment(12, 8), hasTime: false)])[0].items.map(\.id), [1, 2, 3], "entries: without a time, by number")
expect(entries([seen("1", 1, 1, moment(12, 8, 15), voice: "А"), seen("1", 1, 2, moment(12, 8, 14), voice: "Б")])[0].text, "1 сезон, серии 1–2", "entries: several voice-overs aren't named")
expect(entries([seen("1", 1, 1, moment(12, 8, 15)), seen("1", 1, 2, moment(12, 8, 14))])[0].items.map(\.id), [2, 1], "entries: in the order they were watched")
func episodeText(_ all: [(Int, ClosedRange<Int>)]) -> String { HistoryText.episodes(all.flatMap { season, numbers in numbers.map { ("\(season)", "\($0)") } }) }
expect(episodeText([(19, 833 ... 833), (19, 835 ... 840)]), "19 сезон, серии 833, 835–840", "episodes: a gap")
expect(episodeText([(2, 1 ... 3), (1, 10 ... 12)]), "1 сезон: 10–12 · 2 сезон: 1–3", "episodes: two seasons")
expect(HistoryText.episodes((1 ... 9).map { ("1", "\($0 * 2)") }), "1 сезон, серии 2, 4, 6, 8, 10, 12…", "episodes: a long list is cut")
expect(HistoryText.episodes((1 ... 6).map { ("1", "\($0 * 2)") } + [("2", "1")]), "1 сезон, серии 2, 4, 6, 8, 10, 12…", "episodes: cut before the next season")
expect(HistoryText.episodes([("1", "4"), ("1", "")]), "1 сезон, 4 серия, спецвыпуск", "episodes: one and a special")
expect(HistoryText.episodes([("1", ""), ("1", "")]), "1 сезон, 2 спецвыпуска", "episodes: specials only")
expect(HistoryText.time(moment(12, 8, 9, 5), moscow), "09:05", "episodes: the time")

// Search in «История».
func find(_ query: String, _ names: [String], _ episode: String = "") -> HistorySearch.Match? {
    HistorySearch(query)?.match(title: .init(names), episode: .init([episode]))
}
expect(find("ЕЖИК", ["Ёжик в тумане"]), .title, "search: case, and ё as е")
expect(find("ёжик", ["Ежик в тумане"]), .title, "search: е as ё")
expect(find("  тумане   ёжик ", ["Ёжик в тумане"]), .title, "search: words in any order, spaces")
expect(find("river", ["Река", "The Long River"]), .title, "search: the original name")
expect(find("onepart", ["One-Part Story!"]), .title, "search: written together")
expect(find("one part: story", ["One-Part Story!"]), .title, "search: punctuation")
expect(find("туман", ["Ёжик в тумане"]), .title, "search: a beginning of a word")
expect(find("кот", ["Наш котёл"]), .title, "search: inside a word")
expect(find("шко", ["Наш котёл"]), nil, "search: not across two short words")
expect(find("ёжик река", ["Ёжик в тумане"]), nil, "search: every word has to be there")
expect(find("переправа", ["Река"], "Переправа"), .episode, "search: only an episode's name")
expect(find("река переправа", ["Река"], "Переправа"), .episode, "search: of the title and of the episode")
expect(find("река", ["Река"], "Река"), .title, "search: the title first")
expect([HistorySearch("") == nil, HistorySearch(" - ") == nil], [true, true], "search: nothing to look for")
expect(HistorySearch.found(series: 3, films: 1), "Найдено: 3 сериала, 1 фильм", "search: how much")
expect(HistorySearch.found(series: 0, films: 2), "Найдено: 2 фильма", "search: no zeros")
expect(HistorySearch.found(series: 0, films: 0), nil, "search: nothing found")

// The site's page «Доступ запрещён». Made up: only its shape is that of the real one.
let banNow = Date(timeIntervalSince1970: 1_800_000_000)
let banPage = "<html><head><title>Доступ закрыт</title><style>.x{color:red}</style></head><body><div><b>ОШИБКА&nbsp;ДОСТУПА</b><i>101</i></div><h1>Доступ запрещён (причина: Breakdown.)</h1><p>Если это ошибка, напишите в поддержку.</p></body></html>"
func ban(_ page: String) -> SiteBan? { SiteBan.read(page, now: banNow) }
expect(ban(banPage), SiteBan(number: 101, reason: "Breakdown", at: 1_800_000_000), "ban: the page, with its number and reason")
expect(ban(banPage)?.text, "Сайт закрыл вам доступ (ошибка 101, причина: Breakdown)", "ban: what's said")
expect(ban(banPage.uppercased().replacingOccurrences(of: "Ё", with: "Е"))?.number, 101, "ban: any case, no «ё»")
expect(ban("<html><body><b>404</b> Ошибка доступа. Доступ запрещен</body></html>")?.text, "Сайт закрыл вам доступ (ошибка 404)", "ban: the number before it, no reason")
expect(ban("<div>Ошибка доступа</div><div>Доступ запрещён</div>")?.text, "Сайт закрыл вам доступ", "ban: neither, and no whole page")
expect(SiteBan.read(banPage.data(using: .windowsCP1251)!, now: banNow)?.number, 101, "ban: in another encoding")
expect(ban("<html><body><form action=\"/ajax/login/\"></form>Ошибка доступа 101. Доступ запрещён</body></html>")?.number, 101, "ban: with a sign-in form on it")
expect(ban("<html><body><div id=\"wrapper\"><h1>Доступ запрещён</h1><p>Ошибка доступа 101: триллер</p></div></body></html>"), nil, "ban: a title of that name is no refusal")
expect(ban("<div class=\"b-comment\">Ошибка доступа, доступ запрещён</div>"), nil, "ban: a piece of a page with a comment about it")
expect(ban("{\"comments\": \"Ошибка доступа, доступ запрещён\"}"), nil, "ban: the same in JSON")
expect([ban("<html><body>Доступ запрещён</body></html>"), ban("<html><h1>403 Forbidden</h1></html>"), ban(signIn), ban(sitePage), ban("")], [nil, nil, nil, nil, nil], "ban: one phrase, a plain 403, the sign-in page, nothing")
expect([banPage, "<div id=\"wrapper\"></div>", signIn, "<html>Скоро вернёмся</html>"].map(SiteBan.isSitePage), [false, true, true, false], "ban: what tells that the site is back")
var siteLock = SiteLock()
expect([true, false].map { siteLock.allows(isSite: true, isBanned: $0) }, [false, true], "ban: nothing goes to the site, till then all does")
expect(siteLock.allows(isSite: false, isBanned: true), true, "ban: other servers and this Mac aren't closed")
expect([siteLock.begin(), siteLock.begin()], [true, false], "ban: tried once at a time")
expect((1 ... 3).map { _ in siteLock.allows(isSite: true, isBanned: true) }, [true, false, false], "ban: one request by a press, its repeat with other headers included")
siteLock.end()
expect(siteLock.allows(isSite: true, isBanned: true), false, "ban: closed again after it")
expect([siteLock.begin()], [true], "ban: and can be tried again")
siteLock.end()
expect(siteLock.allows(isSite: true, isBanned: true), false, "ban: an unused pass doesn't stay")
expect([("site.example", true), ("WWW.site.example", true), ("img.site.example", false), ("localhost", false)].map { SiteLock.isSite($0.0, mirror: "site.example") == $0.1 }, [true, true, true, true], "ban: which address is the site's")
func closedFor(_ closures: [[Double]], since: Double) -> Double { SiteLock.closed(closures, since: Date(timeIntervalSince1970: since), now: Date(timeIntervalSince1970: 1000)) }
expect([closedFor([[100, 200], [300, 350]], since: 0), closedFor([[100, 200]], since: 150), closedFor([[100, 200]], since: 500), closedFor([[900, 5000], [1]], since: 0)], [150, 50, 0, 100], "ban: a mark doesn't grow old meanwhile")

// «Итоги».
utc.firstWeekday = 2
func date(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
    utc.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
}
func play(_ title: String, _ end: Date, _ minutes: Double, item: String = "", voice: String = "") -> Recap.Play {
    .init(titleId: title, isSeries: !item.isEmpty, item: item, voice: voice, end: end, seconds: minutes * 60)
}

expect(Recap.seconds(position: 600, duration: 1400, finished: false), 600, "recap: left partway")
expect(Recap.seconds(position: 100, duration: 1400, finished: true), 1400, "recap: watched, then looked back into")
expect(Recap.seconds(position: 600, duration: 0, finished: false), 600, "recap: the length isn't known")
expect(Recap.seconds(position: 1500, duration: 1400, finished: false), 1400, "recap: no longer than it is")

let plays = [
    play("film", date(2026, 12, 5, 20), 120, voice: "Дубляж"),
    play("show", date(2026, 12, 5, 22), 40, item: "1|1", voice: "LostFilm"),
    play("show", date(2026, 12, 6, 1), 40, item: "1|2", voice: "LostFilm"),
    play("show", date(2026, 12, 7, 1), 20, item: "1|2"),
    play("film", date(2026, 12, 20, 20), 120, voice: "Дубляж"),
]
let recap = Recap(plays, calendar: utc, bar: .day)
expect(recap.seconds, 340 * 60, "recap: all the time")
expect([recap.films, recap.series, recap.episodes], [1, 1, 2], "recap: watched twice, counted once")
expect(recap.titles.map(\.name), ["film", "show"], "recap: the longest first")
expect(recap.voices, [.init(name: "Дубляж", seconds: 14400), .init(name: "LostFilm", seconds: 4800)], "recap: no unknown voice-over")
expect(recap.bars.map(\.date), [date(2026, 12, 5), date(2026, 12, 6), date(2026, 12, 7), date(2026, 12, 20)], "recap: by day")
expect(recap.bars.first?.seconds, 160 * 60, "recap: a day's bar")
expect(Recap(plays, calendar: utc, bar: .month).bars, [.init(date: date(2026, 12, 1), seconds: 20400)], "recap: by month")
expect(Recap([], calendar: utc, bar: .day).bars.isEmpty, true, "recap: nothing watched")
expect(Recap.genres(recap.titles, of: ["film": ["Драмы", "Зарубежные"], "show": ["Драмы", "Комедии"]]),
       [.init(name: "Драмы", seconds: 20400), .init(name: "Комедии", seconds: 6000)], "recap: genres, not where it was made")

func mark(_ title: String, _ end: Date, _ minutes: Double) -> Recap.Play {
    .init(titleId: title, isSeries: false, item: "", voice: "", end: end, seconds: minutes * 60, isMark: true)
}
expect(Recap.withoutOverlaps([mark("film", date(2026, 12, 6), 120), play("film", date(2026, 12, 5), 30)]).map(\.seconds), [1800, 5400], "recap: a mark adds what wasn't played")
expect(Recap.withoutOverlaps([play("film", date(2026, 12, 5), 120), mark("film", date(2026, 12, 6), 100)]).map(\.seconds), [7200, 0], "recap: played whole, then marked")
expect(Recap.withoutOverlaps([mark("film", date(2026, 12, 6), 120), play("other", date(2026, 12, 5), 30)]).map(\.seconds), [1800, 7200], "recap: a mark on its own is the whole film")
expect(Recap.withoutOverlaps([play("film", date(2026, 12, 5), 120), play("film", date(2026, 12, 9), 120)]).map(\.seconds), [7200, 7200], "recap: watched twice")
expect(
    Recap.joined(journal: [mark("film", date(2026, 12, 23), 100), play("film", date(2026, 12, 20), 30)], imported: [play("film", date(2025, 7, 1), 100)]).map(\.seconds),
    [6000, 1800, 4200], "recap: a mark long after an imported viewing counts, less what was played here"
)

let (firstPlay, christmas) = (date(2026, 11, 14, 12), date(2026, 12, 25, 12))
expect(Recap.period(.month, around: christmas, first: firstPlay, now: christmas, calendar: utc), DateInterval(start: date(2026, 12, 1), end: date(2027, 1, 1)), "recap: a month")
expect(Recap.period(.all, around: christmas, first: firstPlay, now: christmas, calendar: utc), DateInterval(start: date(2026, 11, 1), end: date(2027, 1, 1)), "recap: all the time")
expect(Recap.step(.month, from: christmas, by: -1, first: firstPlay, now: christmas, calendar: utc), date(2026, 11, 25, 12), "recap: a month back")
expect(Recap.step(.year, from: date(2027, 2, 1), by: -1, first: firstPlay, now: date(2027, 2, 1), calendar: utc), firstPlay, "recap: not before the first viewing")
expect(Recap.step(.month, from: christmas, by: 1, first: firstPlay, now: christmas, calendar: utc), christmas, "recap: not past today")

expect(Recap.longestRun([date(2026, 12, 30), date(2026, 12, 31), date(2027, 1, 1), date(2027, 1, 3)], calendar: utc), 3, "recap: days in a row over the new year")
expect(Recap.longestRun([], calendar: utc), 0, "recap: no days")
let weeks = Recap.weeks(DateInterval(start: date(2026, 12, 1), end: date(2027, 1, 1)), calendar: utc)
expect(weeks.count, 5, "recap: December's weeks")
expect(weeks.first?.first, .some(nil), "recap: 1 December is a Tuesday")
expect(weeks.joined().compactMap { $0 }.count, 31, "recap: every day once")

expect([0, 2100, 7200, 45600].map(Recap.time), ["0 мин", "35 мин", "2 ч", "12 ч 40 мин"], "recap: time in words")

// MARK: A file of MyShows

/// The app only reads these files; the checks make their own.
extension Spreadsheet {
    init(sheets: [Sheet]) { self.sheets = sheets }

    func data() -> Data {
        var (strings, places): ([String], [String: Int]) = ([], [:])
        let names = Self.columns(sheets)
        let pages = sheets.map { sheet in
            var xml = Self.head + "<worksheet xmlns=\"\(Self.main)\"><sheetData>"
            for (index, row) in sheet.rows.enumerated() {
                xml += "<row r=\"\(index + 1)\">"
                for (column, cell) in row.enumerated() {
                    switch cell {
                    case .empty: continue
                    case let .number(number): xml += "<c r=\"\(names[column])\(index + 1)\"><v>\(Self.written(number))</v></c>"
                    case let .text(text):
                        let place = places[text] ?? strings.count
                        if place == strings.count { places[text] = place; strings.append(text) }
                        xml += "<c r=\"\(names[column])\(index + 1)\" t=\"s\"><v>\(place)</v></c>"
                    }
                }
                xml += "</row>"
            }
            return xml + "</sheetData></worksheet>"
        }

        let numbers = 1 ... max(sheets.count, 1)
        let types = "application/vnd.openxmlformats-officedocument.spreadsheetml"
        var files: [(String, String)] = [
            ("[Content_Types].xml", Self.head + "<Types xmlns=\"http://schemas.openxmlformats.org/package/2006/content-types\">"
                + "<Default Extension=\"rels\" ContentType=\"application/vnd.openxmlformats-package.relationships+xml\"/>"
                + "<Default Extension=\"xml\" ContentType=\"application/xml\"/>"
                + "<Override PartName=\"/xl/workbook.xml\" ContentType=\"\(types).sheet.main+xml\"/>"
                + "<Override PartName=\"/xl/sharedStrings.xml\" ContentType=\"\(types).sharedStrings+xml\"/>"
                + numbers.map { "<Override PartName=\"/xl/worksheets/sheet\($0).xml\" ContentType=\"\(types).worksheet+xml\"/>" }.joined() + "</Types>"),
            ("_rels/.rels", Self.head + "<Relationships xmlns=\"\(Self.package)\"><Relationship Id=\"rId1\" Type=\"\(Self.office)/officeDocument\" Target=\"xl/workbook.xml\"/></Relationships>"),
            ("xl/workbook.xml", Self.head + "<workbook xmlns=\"\(Self.main)\" xmlns:r=\"\(Self.office)\"><sheets>"
                + sheets.enumerated().map { "<sheet name=\"\(Self.escaped($1.name))\" sheetId=\"\($0 + 1)\" r:id=\"rId\($0 + 1)\"/>" }.joined() + "</sheets></workbook>"),
            ("xl/_rels/workbook.xml.rels", Self.head + "<Relationships xmlns=\"\(Self.package)\">"
                + numbers.map { "<Relationship Id=\"rId\($0)\" Type=\"\(Self.office)/worksheet\" Target=\"worksheets/sheet\($0).xml\"/>" }.joined()
                + "<Relationship Id=\"rId\(sheets.count + 1)\" Type=\"\(Self.office)/sharedStrings\" Target=\"sharedStrings.xml\"/></Relationships>"),
            ("xl/sharedStrings.xml", Self.head + "<sst xmlns=\"\(Self.main)\">"
                + strings.map { "<si><t xml:space=\"preserve\">\(Self.escaped($0))</t></si>" }.joined() + "</sst>"),
        ]
        for (index, page) in pages.enumerated() { files.append(("xl/worksheets/sheet\(index + 1).xml", page)) }
        return Self.zip(files.map { ($0.0, Data($0.1.utf8)) })
    }

    private static let head = "<?xml version=\"1.0\" encoding=\"UTF-8\" standalone=\"yes\"?>\n"
    private static let main = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
    private static let office = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    private static let package = "http://schemas.openxmlformats.org/package/2006/relationships"

    private static func columns(_ sheets: [Sheet]) -> [String] {
        (0 ..< (sheets.flatMap(\.rows).map(\.count).max() ?? 0)).map(letters)
    }

    private static func escaped(_ text: String) -> String {
        var escaped = ""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "&": escaped += "&amp;"
            case "<": escaped += "&lt;"
            case ">": escaped += "&gt;"
            case "\"": escaped += "&quot;"
            case "\t", "\n": escaped.unicodeScalars.append(scalar)
            // XML has no way to write the rest of these.
            case _ where scalar.value < 32 || scalar.value == 0xFFFE || scalar.value == 0xFFFF: continue
            default: escaped.unicodeScalars.append(scalar)
            }
        }
        return escaped
    }

    private static func letters(_ column: Int) -> String {
        var (left, letters) = (column + 1, "")
        while left > 0 {
            letters = String(UnicodeScalar(UInt8(65 + (left - 1) % 26))) + letters
            left = (left - 1) / 26
        }
        return letters
    }

    private static func zip(_ files: [(name: String, data: Data)]) -> Data {
        var (archive, list) = (Data(), Data())
        func put(_ number: Int, _ count: Int, _ data: inout Data) {
            for index in 0 ..< count { data.append(UInt8(truncatingIfNeeded: number >> (8 * index))) }
        }
        for file in files {
            let (source, name) = ([UInt8](file.data), Data(file.name.utf8))
            var packed = [UInt8](repeating: 0, count: source.count + 64)
            let count = source.isEmpty ? 0 : compression_encode_buffer(&packed, packed.count, source, source.count, nil, COMPRESSION_ZLIB)
            // 0: it didn't get smaller.
            let body = count > 0 ? Data(packed.prefix(count)) : file.data
            let start = archive.count
            func describe(_ data: inout Data) {
                put(20, 2, &data)
                put(0x0800, 2, &data)
                put(count > 0 ? 8 : 0, 2, &data)
                // 1 January 1980: the format has no «no date».
                put(0, 2, &data)
                put(0x21, 2, &data)
                put(Int(checksum(source)), 4, &data)
                put(body.count, 4, &data)
                put(source.count, 4, &data)
                put(name.count, 2, &data)
                put(0, 2, &data)
            }
            put(0x0403_4B50, 4, &archive)
            describe(&archive)
            archive += name + body
            put(0x0201_4B50, 4, &list)
            put(20, 2, &list)
            describe(&list)
            put(0, 10, &list)
            put(start, 4, &list)
            list += name
        }
        let start = archive.count
        archive += list
        put(0x0605_4B50, 4, &archive)
        put(0, 4, &archive)
        put(files.count, 2, &archive)
        put(files.count, 2, &archive)
        put(list.count, 4, &archive)
        put(start, 4, &archive)
        put(0, 2, &archive)
        return archive
    }

    private static let checksums: [UInt32] = (0 ..< 256).map { index in
        (0 ..< 8).reduce(UInt32(index)) { value, _ in value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
    }

    private static func checksum(_ bytes: [UInt8]) -> UInt32 {
        ~bytes.reduce(~UInt32(0)) { checksums[Int(UInt8(truncatingIfNeeded: $0) ^ $1)] ^ ($0 >> 8) }
    }
}

func cells(_ texts: String...) -> [Spreadsheet.Cell] { texts.map { $0.isEmpty ? .empty : Double($0).map(Spreadsheet.Cell.number) ?? .text($0) } }
let book = Spreadsheet(sheets: [
    .init(name: "Сериалы", rows: [
        cells("Название", "Статус", "Оценка", "Длительность серии, мин.", "Просмотрено эпизодов", "Осталось эпизодов", "Потрачено часов", "Осталось часов"),
        cells("Маяк", "Смотрю", "4.5", "50", "2", "3", "1", "2"),
        cells("Twins", "Смотрю", "", "30", "2", "0", "1", "0"),
        cells("Twins", "Полностью посмотрел", "5", "20", "3", "0", "1", "0"),
        cells("Later & <co>", "Буду смотреть", "", "40", "0", "8", "0", "5"),
    ]),
    .init(name: "Эпизоды", rows: [
        cells("Сериал", "Сезон", "Эпизод", "Название", "Дата просмотра", "Оценка"),
        cells("Маяк", "1", "2", "Туман \"и\" дождь", "2026-03-02", "5"),
        cells("Маяк", "1", "", "Special", "2026-03-02", ""),
        cells("Маяк", "1", "", "Other special", "2026-03-02", ""),
        cells("Маяк", "1", "1", "Огонь", "2026-03-01", ""),
        cells("Twins", "1", "2", "", "2026-05-02", ""),
        cells("Twins", "1", "1", "", "2026-05-01", ""),
        cells("Twins", "1", "3", "", "2015-05-03", ""),
        cells("Twins", "1", "2", "", "2015-05-02", ""),
        cells("Twins", "1", "1", "", "2015-05-01", ""),
    ]),
    .init(name: "Фильмы", rows: [
        cells("Название", "Статус", "Длительность фильма, мин.", "Дата просмотра", "Оценка"),
        cells("Remake", "Полностью посмотрел", "110", "2026-05-21", ""),
        cells("Remake", "Полностью посмотрел", "101", "2026-05-21", "3"),
        cells("Someday", "Буду смотреть", "", "", ""),
    ]),
])
let packed = book.data()
// A row's empty cells at the end aren't written.
func trimmed(_ book: Spreadsheet?) -> [[[Spreadsheet.Cell]]] {
    (book?.sheets ?? []).map { $0.rows.map { row in Array(row.prefix((row.lastIndex { $0 != .empty } ?? -1) + 1)) } }
}
expect(trimmed(try? Spreadsheet(packed)), trimmed(book), "xlsx: read")
let shows = try! MyShowsFile(packed)
expect(shows.titles.map(\.key), ["series|Маяк", "series|Twins", "series|Twins#2", "series|Later & <co>", "film|Remake", "film|Remake#2", "film|Someday"], "myshows: every title, namesakes apart")
expect(shows.titles.map(\.minutes), [50, 20, 30, 40, 101, 110, 0], "myshows: namesakes by when they were watched, then by length")
expect(Dictionary(grouping: shows.episodes, by: \.titleKey).mapValues(\.count), ["series|Маяк": 4, "series|Twins": 3, "series|Twins#2": 2], "myshows: whose episodes")
expect(Set(shows.episodes.map(\.key)).count, 9, "myshows: specials without a number aren't lost")
expect(shows.titles.map(\.status), ["Смотрю", "Полностью посмотрел", "Смотрю", "Буду смотреть", "Полностью посмотрел", "Полностью посмотрел", "Буду смотреть"], "myshows: statuses")
expect(shows.titles.map(\.rating), [4.5, 5, nil, nil, 3, nil, nil], "myshows: ratings")
expect(shows.titles.map(\.left), [3, 0, 0, 8, nil, nil, nil], "myshows: episodes left")
expect(shows.titles.map(\.day), ["", "", "", "", "2026-05-21", "2026-05-21", ""], "myshows: when the films were watched")
expect(shows.episodes.first { $0.key == "series|Маяк|1|2" }.map { [$0.name, $0.day, $0.rating.map { "\($0)" } ?? ""] }, ["Туман \"и\" дождь", "2026-03-02", "5.0"], "myshows: an episode")
var shuffled = book
shuffled.sheets[0].rows.swapAt(2, 3)
expect(Set(try! MyShowsFile(shuffled).episodes.map { "\($0.key) \($0.day)" }), Set(shows.episodes.map { "\($0.key) \($0.day)" }), "myshows: the same lines when a namesake's status moved it")

func failure(_ data: Data, most: Int = 1_000_000) -> String {
    do { _ = try MyShowsFile(Spreadsheet(data, most: most)); return "read" } catch { return "\(error)" }
}
expect(failure(Data("hello, this is no archive".utf8)), "notSpreadsheet", "xlsx: some other file")
expect(failure(packed.prefix(packed.count / 2)), "damaged", "xlsx: cut short")
expect(failure(packed, most: 3000), "tooBig", "xlsx: unpacks to too much")
expect(failure(Spreadsheet(sheets: [.init(name: "Лист1", rows: [cells("a", "b")])]).data()), "notMyShows", "xlsx: some other table")
expect(MyShowsFile.date("2026-03-02", calendar: utc), date(2026, 3, 2, 12), "myshows: noon of the day")

// MARK: How much there is in «История»

func line(_ title: String, _ item: String? = nil) -> HistoryCounts.Line { .init(titleId: title, isSeries: item != nil, item: item ?? "") }
expect([0, 7, 999, 1000, 14254, 1_000_000, -1500].map(\.grouped), ["0", "7", "999", "1\u{A0}000", "14\u{A0}254", "1\u{A0}000\u{A0}000", "-1\u{A0}500"], "numbers: thousands apart")
let counts = HistoryCounts([line("a", "1|1"), line("a", "1|2"), line("a", "1|2"), line("b", "1|1"), line("f"), line("f"), line("g")])
expect([counts.viewings, counts.series, counts.episodes, counts.films, counts.titles], [7, 2, 3, 2, 4], "history: a title counts once, so does an episode watched twice")
expect([counts.text, counts.seriesText, counts.filmsText], ["7 просмотров · 2 сериала · 2 фильма", "2 сериала · 3 серии", "2 фильма"], "history: how much of what")
expect([HistoryCounts().text, HistoryCounts([line("f")]).text, HistoryCounts([line("a", "1|1")]).filmsText], [nil, "1 просмотр · 1 фильм", nil], "history: nothing said of what there's none of")
let many = HistoryCounts((0 ..< 338).flatMap { title in (0 ..< 42).map { line("s\(title)", "1|\($0)") } })
expect([many.seriesText], ["338 сериалов · 14\u{A0}196 серий"], "history: thousands of episodes are still so many series")

// MARK: What to synchronize

func item(_ id: String, _ isSeries: Bool, _ name: String, _ day: String, _ section: ImportChoice.Section = .add) -> ImportChoice.Item {
    .init(id: id, isSeries: isSeries, name: name, detail: "", status: "", day: day, section: section)
}
let offered = [item("1", true, "Alpha", "2024-01-05"), item("2", false, "Ёлка", "2025-02-01"), item("3", true, "Beta", "2025-03-01"), item("4", false, "Alphabet", ""),
               item("5", true, "Alpha Two", "2025-01-01", .behind), item("6", false, "Alpha Three", "", .skipped), item("7", false, "Alpha Four", "", .already)]
var kinds = ImportChoice(offered)
expect(kinds.filters, [.all, .series, .films], "choice: both kinds")
expect(kinds.groups.map { $0.items.map(\.id) }, [["3", "1"], ["2", "4"]], "choice: series apart from films")
kinds.filter = .films
kinds.setShown(true)
expect(kinds.chosen, ["2", "4"], "choice: all of the films only")
kinds.section = .behind
expect(kinds.filters, [.all, .series, .films], "choice: the one that's on stays, with nothing in it")
expect(kinds.shown.isEmpty && kinds.groups.isEmpty, true, "choice: it's on in every section")
kinds.filter = .all
expect(kinds.filters, [.all, .series], "choice: a kind with nothing in it isn't offered")
expect(ImportChoice([offered[1], offered[3]]).filters, [], "choice: only films were imported")

var choice = ImportChoice(offered)
expect(choice.shown.map(\.id), ["3", "2", "1", "4"], "choice: the latest watched first")
expect(choice.chosen, [], "choice: nothing to begin with")
expect(choice.sections, [.add, .behind, .already, .skipped], "choice: all that have something")
expect(ImportChoice([offered[6]]).section, .already, "choice: opens at what there is")
choice.query = " елк"
expect(choice.shown.map(\.id), ["2"], "choice: found by a part of the name")
choice.query = "ALPHA"
choice.setShown(true)
expect(choice.chosen, ["1", "4"], "choice: «Выбрать все» is of what's found, and never of what the site is behind in")
choice.filter = .films
choice.setShown(false)
expect(choice.chosen, ["1"], "choice: «Снять все» leaves what isn't shown")
(choice.query, choice.filter) = ("", .films)
choice.setShown(true)
for id in ["none", "6"] { choice.set(id, true) }
expect([choice.chosenSeries, choice.chosenFilms], [1, 2], "choice: only what the site can be told of")
(choice.section, choice.filter) = (.already, .all)
choice.setShown(true)
expect([choice.chosen.count, choice.chosenForSite], [4, 3], "choice: what's there already is added here only")
choice.setShown(false)
choice.section = .behind
choice.setShown(true)
expect([choice.chosen, choice.keepChosen(), choice.chosen], [["1", "2", "4", "5"], ["5"], ["1", "2", "4"]], "choice: «Оставить как есть»")
expect(choice.section == .add && choice.sections == [.add, .already, .skipped], true, "choice: an empty section goes away")
expect(ImportChoice(offered, chosen: ["1", "5", "6", "gone"]).chosen, ["1", "5"], "choice: what was chosen before and hasn't gone")

var open = ImportChoice(offered)
(open.section, open.query) = (.behind, "alpha")
open.set("5", true)
open.set("1", true)
let later = open.updated(ImportChoice([item("1", true, "Alpha", "2024-01-05", .sent), offered[4], item("8", false, "Gamma", "2025-05-05")], chosen: ["8"], sending: ["8"]))
expect([later.chosen, later.sending], [["5"], ["8"]], "choice: new answers don't touch the ticks, what's sent can't be ticked")
expect(later.section == .behind && later.query == "alpha" && later.chosen(.behind) == 1 && later.chosen(.add) == 0, true, "choice: new answers don't move what's shown")

func sentItem(_ id: String, _ isSeries: Bool, _ outcome: SentImport.Outcome, _ at: Double, day: String = "") -> ImportChoice.Item {
    .init(id: id, isSeries: isSeries, name: "Title \(id)", detail: "", status: "", day: day, section: .sent, outcome: outcome, at: at)
}
var sentOnes = ImportChoice([sentItem("1", true, .sent, 100), sentItem("2", false, .sent, 300), sentItem("3", true, .waiting, 200), sentItem("4", false, .refused, 50), sentItem("5", true, .sent, 0, day: "2020-01-01"), sentItem("6", true, .sent, 0, day: "2021-01-01")])
expect(sentOnes.section, .sent, "sent: opens at them when there's nothing else")
expect(sentOnes.groups.map(\.title), ["Ждёт отправки на сайт", "На сайт не отправлено", "Отправлено на сайт"], "sent: by how it ended")
expect(sentOnes.groups.map { $0.items.map(\.id) }, [["3"], ["4"], ["2", "1", "6", "5"]], "sent: the latest first, those of unknown time last")
sentOnes.setShown(true)
sentOnes.set("1", true)
expect(sentOnes.chosen, [], "sent: nothing to tick")
sentOnes.filter = .films
expect(sentOnes.shown.map(\.id).sorted(), ["2", "4"], "sent: only films")
sentOnes.query = "title 2"
expect(sentOnes.shown.map(\.id), ["2"], "sent: found by name")

func ended(_ state: ImportSyncRule.State, _ outcome: SentImport.Outcome?, queued: Bool = false, tick: Bool = false, added: Bool = false) -> SentImport.Outcome? {
    SentImport.outcome(state, record: outcome.map { SentImport(titleId: "1", at: 1, outcome: $0) }, isQueued: queued, isTickQueued: tick, isAdded: added)?.outcome
}
let endings: [SentImport.Outcome?] = [
    ended(.sent, .sent), ended(.sent, nil), ended(.sent, .waiting, queued: true), ended(.sent, .sent, tick: true),
    ended(.sent, .refused), ended(.sent, .waiting), ended(.refused, nil),
]
let expected: [SentImport.Outcome?] = [.sent, .sent, .waiting, .waiting, .refused, .refused, .refused]
expect(endings, expected, "sent: how it ended")
expect(ImportSyncRule.State.allCases.filter { ended($0, nil) != nil }, [.sent, .refused], "sent: nothing else is among them")
typealias Tab = ImportChoice.Section
expect(ImportSyncRule.State.allCases.filter { Tab($0, lacks: 0, isAdded: true) == .sent && ended($0, nil, added: true) == nil }, [], "sent: how it ended is said of each")
expect(ImportSyncRule.State.allCases.filter { Tab($0, lacks: 1) == .sent }, [.sent], "sent: by an earlier build")
expect([Tab(.left, lacks: 0), Tab(.left, lacks: 5), Tab(.declined, lacks: 5, isKept: true), Tab(.declined, lacks: 5)], [.settled, .already, .settled, .skipped], "tabs: offered only when a tick adds something")
expect([Tab(.add, lacks: 0), Tab(.behind, lacks: 0)], [.add, .behind], "tabs: all of it is here, but the site lacks it")
expect([Tab(.missing, lacks: 1), Tab(.unsure, lacks: 1), Tab(.refused, lacks: 1)], [.missing, .skipped, .skipped], "tabs: not on the site, apart from the rest")
expect([Tab(.agreed, lacks: 1), Tab(.agreed, lacks: 0, isAdded: true), Tab(.refused, lacks: 0, isAdded: true)], [.add, .sent, .sent], "tabs: once chosen it isn't offered again")
expect(Tab.allCases.filter(\.isOffered), [.add, .behind, .already], "tabs: where there are ticks")
expect(Tab.allCases.filter(\.goesToSite), [.add, .behind], "tabs: the site hears nothing of what it has")

func isIn(_ state: ImportSyncRule.State, until: String? = nil, day: String = "2025-05-05") -> Bool { SentImport.isAdded(day: day, until: until, state: state) }
expect(ImportSyncRule.State.allCases.filter { isIn($0) }, [.sent], "added: a file adds nothing by itself; what an earlier build sent is in")
expect(ImportSyncRule.State.allCases.filter { !isIn($0, until: "2025-05-05") }, [], "added: chosen, whatever the site says")
expect([isIn(.waiting, until: "2025-05-05"), isIn(.waiting, until: "2025-05-05", day: "2025-06-01")], [true, false], "added: another file takes nothing away, and its new episodes wait to be chosen")
expect(SentImport.detail(place: "1 сезон, 5 серия", outcome: .sent, reason: nil, day: "25 декабря", time: "23:40"), "1 сезон, 5 серия · 25 декабря, 23:40", "sent: what and when")
expect(SentImport.detail(place: nil, outcome: .sent, reason: nil, day: nil, time: nil), "Просмотрен", "sent: by an earlier build, no time")
expect(SentImport.detail(place: nil, outcome: .refused, reason: "сайт не принял отметку", day: "25 декабря", time: "23:40"), "Просмотрен · сайт не принял отметку", "sent: why it wasn't taken")

typealias SyncState = ImportSyncRule.State
func goes(checks: Bool, sends: Bool) -> [SyncState] { SyncState.allCases.filter { SyncState.goes($0.rawValue, checks: checks, sends: sends) } }
expect(goes(checks: false, sends: true), [.agreed, .chosen], "sync: only what was chosen goes, also when an earlier version said «go on»")
expect(goes(checks: true, sends: false), [.waiting], "sync: asking sends nothing")
expect(goes(checks: false, sends: false), [], "sync: stopped")
expect(SyncState.goes("something newer", checks: true, sends: true), false, "sync: a state of a later version")
expect([SyncState.add, .agreed, .behind, .chosen, .sent, .left, .waiting].map { $0.picked(true) }, [.agreed, .agreed, .chosen, .chosen, .sent, .left, .waiting], "sync: chosen")
expect([SyncState.add, .agreed, .behind, .chosen, .sent, .left, .waiting].map { $0.picked(false) }, [.add, .add, .behind, .behind, .sent, .left, .waiting], "sync: taken off")
expect(SyncState.allCases.filter { ImportChoice.Section($0, lacks: 1) == nil }, [.waiting], "sync: every answer is shown somewhere")
expect(SyncState.allCases.filter { [.skipped, .missing].contains(ImportChoice.Section($0, lacks: 1)) && $0.reason.isEmpty }, [], "sync: why it's skipped is said")
let (was, isNow) = (EpisodePlace(season: 1, episode: 2), EpisodePlace(season: 1, episode: 4))
expect([.add, .behind, .already, .declined].map { ImportSyncRule.confirms(.agreed, $0, seen: nil, now: nil) }, [true, false, false, false], "sync: sent only while the site still lacks it")
expect([ImportSyncRule.confirms(.chosen, .behind, seen: was, now: was), ImportSyncRule.confirms(.chosen, .behind, seen: was, now: isNow), ImportSyncRule.confirms(.chosen, .already, seen: was, now: isNow), ImportSyncRule.confirms(.chosen, .add, seen: was, now: nil)], [true, false, false, false], "sync: moved only from the place that was shown")
expect(ImportSyncRule.confirms(.add, .add, seen: nil, now: nil), false, "sync: what wasn't chosen is never confirmed")
expect([ImportSyncRule.instead(.agreed, .already), ImportSyncRule.instead(.agreed, .behind), ImportSyncRule.instead(.chosen, .add), ImportSyncRule.instead(.chosen, .behind)], [.left, .behind, .declined, .behind], "sync: what it is instead")
expect([ImportSyncRule.mayBe("Name (2011)", details: "2011, США, Драмы"), ImportSyncRule.mayBe("Name (2011)", details: "2005, США"), ImportSyncRule.mayBe("Name (2011)", details: nil), ImportSyncRule.mayBe("Name", details: "2005, США")], [true, false, true, true], "sync: a card of another year isn't opened")

// MARK: What's said of an import

expect([(1, 0), (0, 2), (14, 5), (0, 0)].map { ImportText.watched(episodes: $0.0, films: $0.1) }, ["1 серия", "2 фильма", "14 серий, 5 фильмов", nil], "import text: what was watched")
let abouts = [(true, true), (true, false), (false, true)].map { ImportText.about(.add, hasSeries: $0.0, hasFilms: $0.1) }
expect(abouts.map { $0.contains("фильм") }, [true, false, true], "import text: films only where there are any")
expect(abouts.map { $0.contains("сериал") }, [true, true, false], "import text: series only where there are any")
expect(ImportText.effect(toSite: 1).contains("сегодняшняя") && ImportText.effect(toSite: 1).contains("отменить всё разом нельзя"), true, "import text: what can't be undone is said")
expect([0, 1].map { ImportText.effect(toSite: $0).contains("«Истории» и «Итогах»") }, [true, true], "import text: what's added here is said")
expect(ImportText.effect(toSite: 0).hasSuffix("На сайте ничего не изменится."), true, "import text: only here")
expect([ImportText.adds(95, of: 100, isSeries: true), ImportText.adds(1, of: 1, isSeries: true), ImportText.adds(1, of: 1, isSeries: false)], ["Добавит 95 серий из 100", "Добавит 1 серию", "В КиноЗале ещё нет"], "import text: how much is added")
expect(ImportText.check(series: 0, films: 0, minutes: 1), nil, "import text: nothing to ask about")
expect([1, 2, 5].map { ImportText.check(series: 0, films: $0, minutes: 1)?.contains("ериал") }, [false, false, false], "import text: only films, no word of series")
expect([1, 2, 5].map { ImportText.check(series: $0, films: 0, minutes: 1)?.contains("фильм") }, [false, false, false], "import text: only series, no word of films")
expect(ImportText.check(series: 338, films: 288, minutes: 144)?.hasPrefix("КиноЗал поищет на сайте 338 сериалов и 288 фильмов"), true, "import text: how many are asked about")
expect([ImportText.ready(add: 0, behind: 0), ImportText.ready(add: 4, behind: 0), ImportText.ready(add: 4, behind: 1)], ["Нового для сайта нет", "Можно добавить: 4", "Можно добавить: 4 · Сайт отстаёт: 1"], "import text: the answers are here")
expect(ImportText.chosen(series: 12, films: 3, toSite: 10, minutes: 8), "Выбрано: 12 сериалов и 3 фильма · на сайт уйдёт 10, примерно 8 мин", "import text: how many are chosen")
expect(ImportText.chosen(series: 0, films: 2, toSite: 0, minutes: 1), "Выбрано: 2 фильма", "import text: nothing for the site, no zero")
expect(ImportText.chosen(series: 0, films: 0, toSite: 0, minutes: 1), "Ничего не выбрано", "import text: none chosen")
func status(added: Int = 0, sent: Int = 0, checked: Int, chosen: Int = 0, changed: Int = 0) -> String { ImportText.status(added: added, sent: sent, checked: checked, total: 626, chosen: chosen, changed: changed) }
expect([status(checked: 0), status(checked: 120), status(checked: 626)], ["С сайтом ещё не сверено", "Сверено 120 из 626", "Сверено с сайтом"], "import text: how far the asking is")
expect(status(added: 5, sent: 2, checked: 626, chosen: 1, changed: 3), "Добавлено: 5 · Отправлено на сайт: 2 · Ждёт отправки: 1 · Не отправлено, на сайте уже иначе: 3", "import text: how the sending went")
expect([0, 1].map { ImportText.removal(sent: $0).contains("отправленные") }, [false, true], "import text: deleting")

// MARK: The imported and the site

expect(ImportSyncRule.last([("1", "9"), ("2", "1"), ("2", ""), ("1", "12")]), at(2, 1), "sync: the furthest episode")
expect(ImportSyncRule.series(last: at(3, 1), site: nil, isOnSite: false), .add, "sync: the site doesn't have it")
expect(ImportSyncRule.series(last: at(3, 1), site: at(2, 4), isOnSite: true), .behind, "sync: the site is seasons behind")
expect(ImportSyncRule.series(last: at(3, 5), site: at(3, 4), isOnSite: true), .behind, "sync: the site is an episode behind")
expect(ImportSyncRule.series(last: at(3, 1), site: at(3, 1), isOnSite: true), .already, "sync: the same place")
expect(ImportSyncRule.series(last: at(3, 1), site: at(4, 1), isOnSite: true), .already, "sync: the site is further")
expect(ImportSyncRule.series(last: at(3, 1), site: nil, isOnSite: true), .already, "sync: where the site is isn't known")
expect(ImportSyncRule.series(last: nil, site: nil, isOnSite: false), .already, "sync: only specials")
expect(ImportSyncRule.series(last: at(3, 1), site: nil, isOnSite: false, here: at(3, 2)), .already, "sync: further here")
expect(ImportSyncRule.series(last: at(3, 1), site: at(1, 1), isOnSite: true, isNewerHere: true), .already, "sync: watched here since")
expect(ImportSyncRule.series(last: at(3, 1), site: nil, isOnSite: false, isTakenOff: true), .declined, "sync: taken off by hand")
expect(ImportSyncRule.series(last: at(3, 1), site: at(2, 4), isOnSite: true, kept: at(3, 1)), .declined, "sync: left as it is")
expect(ImportSyncRule.series(last: at(3, 2), site: at(2, 4), isOnSite: true, kept: at(3, 1)), .behind, "sync: a new import went further than what was left")
expect(ImportSyncRule.isOffered(at(3, 1), among: [at(1, 1), at(2, 1)]), false, "sync: the seasons are numbered otherwise")
expect(ImportSyncRule.isOffered(at(2, 1), among: [at(1, 1), at(2, 1)]), true, "sync: the page has the episode")
expect(ImportSyncRule.film(isOnSite: false), .add, "sync: a film the site doesn't have")
expect(ImportSyncRule.film(isOnSite: true), .already, "sync: a film in its list")
expect(ImportSyncRule.film(isOnSite: false, isTakenOff: true), .declined, "sync: a film's mark taken back")
expect(ImportSyncRule.goesOn(.stopped, isAsked: true, isSameAccount: true), true, "sync: asked for right after a stop")
expect(ImportSyncRule.goesOn(.stopped, isAsked: false, isSameAccount: true), false, "sync: stopped")
expect(ImportSyncRule.goesOn(.through, isAsked: true, isSameAccount: true), true, "sync: asked for at the very end")
expect(ImportSyncRule.goesOn(.failed, isAsked: true, isSameAccount: true), false, "sync: not tried again after a failure")
expect(ImportSyncRule.goesOn(.failed, isAsked: true, isSameAccount: false), true, "sync: another account asks")
expect([0, 3599, 3600, -1].map { ImportSyncRule.isRecent(Date(timeIntervalSince1970: 1000), now: Date(timeIntervalSince1970: 1000 + $0)) }, [true, true, false, false], "sync: an hour for the list, while only asking")

var pace = ImportPace()
expect((1 ... 3).map { _ in pace.hitched() }, [300, 300, nil], "pace: no answer three times in a row, and it stops")
pace = ImportPace()
_ = pace.hitched()
pace.answered()
expect((1 ... 3).map { _ in pace.hitched() }, [300, 300, nil], "pace: an answer in between")
expect([ImportPace.between, ImportPace.betweenByHand], [20 ... 40, 5 ... 10], "pace: between two requests")
expect([ImportPace.batch, Int(ImportPace.rest), ImportPace.voices], [20, 300, 5], "pace: a break after twenty, five voice-overs by a press")
let noon = ISO8601DateFormatter().date(from: "2026-12-25T12:00:00Z")!
expect(["120", " 0 ", "", "soon", "-5", "Fri, 25 Dec 2026 12:10:00 GMT"].map { ImportPace.retryAfter($0, now: noon) }, [120, 0, nil, nil, nil, 600], "pace: Retry-After")
expect(ImportPace.retryAfter(nil, now: noon), nil, "pace: no Retry-After")
var gmt = Calendar(identifier: .gregorian)
gmt.timeZone = TimeZone(identifier: "GMT")!
expect(ImportPace.requests(series: 2, films: 3), 13, "pace: requests a title takes")
expect([1, 60, 600].map { ImportPace.minutes(requests: $0) }, [1, 46, 460], "pace: how long, with the pauses and the breaks")

/// A request goes at `$0` seconds after noon, answered at once.
func goes(_ turns: inout ImportTurns, _ seconds: Double) { let at = noon.addingTimeInterval(seconds); turns.asked(now: at); turns.answered(now: at) }
func turn(_ turns: ImportTurns, _ seconds: Double, gap: Double = 30, isPressed: Bool = false) -> ImportTurns.Turn { turns.turn(gap: gap, isPressed: isPressed, now: noon.addingTimeInterval(seconds)) }
func at(_ seconds: Double) -> Date { noon.addingTimeInterval(seconds) }
var turns = ImportTurns()
expect(turn(turns, 0), .go, "turns: the first at once")
goes(&turns, 0)
expect([turn(turns, 29), turn(turns, 30)], [.wait(until: at(30), reason: nil), .go], "turns: a pause between two")
expect(turn(turns, 6, gap: 5), .go, "turns: shorter by hand, by the same count")
expect(turn(turns, -100), .go, "turns: the clock was set back")
for number in 1 ..< 20 { goes(&turns, Double(number) * 30) }
expect([turn(turns, 600), turn(turns, 575, gap: 5), turn(turns, 870)], [.wait(until: at(870), reason: .rest), .wait(until: at(870), reason: .rest), .go], "turns: a break after twenty, for the windows too")
goes(&turns, 870)
expect(turn(turns, 900), .go, "turns: twenty more after it")
turns = ImportTurns()
for number in 0 ..< 19 { goes(&turns, Double(number) * 30) }
goes(&turns, 2000)
expect(turn(turns, 2030), .go, "turns: a long pause was a break already")
turns = ImportTurns()
for number in 0 ..< 1000 { goes(&turns, Double(number) * 400) }
expect(turn(turns, 400_000), .go, "turns: no limit for a day")

turns = ImportTurns()
turns.asked(now: noon)
turns.refused(retryAfter: nil, now: noon)
expect([turn(turns, 60), turn(turns, 86399, isPressed: true), turn(turns, 900_000)], [.closed(until: at(86400)), .closed(until: at(86400)), .closed(until: at(86400))], "turns: the first refusal closes it: not by itself, not by a press before a day is over")
expect(turn(turns, 86400, isPressed: true), .go, "turns: a day later, by a press")
expect(try JSONDecoder().decode(ImportTurns.self, from: JSONEncoder().encode(turns)), turns, "turns: the same after a restart")
turns.refused(retryAfter: nil, now: at(86400))
expect(turns.opens, at(3 * 86400), "turns: refused again, twice as long")
turns.answered(now: at(3 * 86400))
expect([turns.isClosed, turn(turns, 3 * 86400 + 60) == .go], [false, true], "turns: an answer opens it")
turns.refused(retryAfter: nil, now: at(3 * 86400 + 90))
expect(turns.opens, at(7 * 86400 + 90), "turns: one answer doesn't make up for it")
for number in 0 ..< 150 { turns.answered(now: at(8 * 86400 + Double(number))) }
turns.refused(retryAfter: 60, now: at(9 * 86400))
expect(turns.opens, at(10 * 86400), "turns: long without a refusal, anew; never less than ours")
turns = ImportTurns()
turns.refused(retryAfter: 200_000, now: noon)
expect(turns.opens, at(200_000), "turns: longer when the site asks for it")
expect([401, 403, 429, 451, 503, 404, 500, 200].map { SiteRefusal.codes.contains($0) }, [true, true, true, true, true, false, false, false], "turns: which answers are a refusal")
expect(["<!DOCTYPE html><html>Проверка браузера</html>", banPage, signIn, "<html><div id=\"wrapper\"></div></html>", "<li class=\"b-simple_episode__item\">", "{\"seasons\": \"\"}"].map(SiteRefusal.isStub), [true, true, false, false, false, false], "turns: another page in place of an answer is one too")

func paused(_ reason: ImportPace.Reason, _ seconds: Double) -> String { ImportText.pause(reason, until: at(seconds), now: noon, calendar: gmt) }
expect([paused(.rest, 300), paused(.silent, 43740)], ["Перерыв, чтобы не перегружать сайт, до 12:05", "Сайт не отвечает, до 26 декабря, 0:09"], "import text: a pause, and why")
expect(ImportText.later(.rest, until: at(300), now: noon, calendar: gmt), "Перерыв, чтобы не перегружать сайт. Попробуйте после 12:05.", "import text: the same in a window")
expect([ImportText.closed(until: at(86400), now: noon, calendar: gmt), ImportText.closed(until: noon, now: noon, calendar: gmt)], ["Сайт отказал в доступе. Сверка остановлена, проверенное сохранено. Продолжить можно с 26 декабря, 12:00", "Сайт отказал в доступе. Сверка остановлена, проверенное сохранено"], "import text: refused")
expect([ImportText.banned(101), ImportText.banned(nil)], ["Сайт закрыл доступ (ошибка 101). Проверенное сохранено. Продолжайте, когда сайт снова откроется у вас в браузере", "Сайт закрыл доступ. Проверенное сохранено. Продолжайте, когда сайт снова откроется у вас в браузере"], "import text: «Доступ запрещён»")
expect([ImportSyncRule.lacking(seen: 1, isWhole: false), ImportSyncRule.lacking(seen: 6, isWhole: false), ImportSyncRule.lacking(seen: 20, isWhole: true)], ["серия не найдена в одной озвучке", "серия не найдена в 6 озвучках, есть и другие", "на сайте нет такой серии"], "voices: how far it was looked for")
expect(ImportText.stopped(.listless), "Остановилось. Не удаётся получить с сайта списки серий. Можно продолжить позже", "import text: why it stopped")
expect(ImportText.checked(78, of: 616, minutes: 290), "Сверено 78 из 616 · осталось примерно 5 ч", "import text: how long the rest takes")

func found(_ id: String, _ name: String, isSeries: Bool = false, _ minutes: Double?) -> ImportSyncRule.Candidate {
    .init(id: id, names: [name, "Имя"], isSeries: isSeries, minutes: minutes)
}
func match(_ name: String, isSeries: Bool = false, _ minutes: Double, twins: Bool = false, _ found: ImportSyncRule.Candidate...) -> ImportSyncRule.Match {
    ImportSyncRule.match(name: name, isSeries: isSeries, minutes: minutes, hasNamesakes: twins, among: found)
}
expect(match("Amélie & Co.", 100, found("1", "Amelie and co", 101)), .found("1"), "match: case, accents, punctuation")
expect(match("Second", 100, found("1", "First / Second", 100)), .found("1"), "match: one of several names")
expect(match("Show", 100, found("1", "Show", isSeries: true, 100)), .missing, "match: a series isn't a film")
expect(match("Show", 100, found("1", "Showdown", 100)), .missing, "match: only a part of the name")
expect(match("Remake", 101, found("1", "Remake", 110), found("2", "Remake", 102)), .found("2"), "match: a remake by the length")
expect(match("Remake", 101, found("1", "Remake", 130)), .unsure, "match: a film of another length")
expect(match("Remake", 101, found("1", "Remake", 100), found("2", "Remake", 102)), .unsure, "match: two alike")
expect(match("Show", isSeries: true, 50, found("1", "Show", isSeries: true, 42)), .found("1"), "match: a series' length is an average")
expect(match("Show", isSeries: true, 50, twins: true, found("1", "Show", isSeries: true, 42)), .unsure, "match: a namesake of another length")

let fourYears = DateInterval(start: date(2023, 1, 1), end: date(2027, 1, 1))
expect(Recap.bar(.all, fourYears, calendar: utc), .year, "recap: many years are shown by year")
expect(Recap.bar(.all, DateInterval(start: date(2025, 1, 1), end: date(2027, 1, 1)), calendar: utc), .month, "recap: two years by month")
expect(Recap.longestDay([date(2026, 1, 1): 90000, date(2026, 1, 2): 7200, date(2026, 1, 3): 3600])?.day, date(2026, 1, 2), "recap: marked in one go is no long day")

// «Name (US)», «Name (2011)».
expect(MyShowsFile.Name("Маяк (US)"), MyShowsFile.Name("Маяк (US) "), "names: the country in brackets")
expect([MyShowsFile.Name("Tidewater (US)").base, MyShowsFile.Name("Tidewater (US)").country], ["Tidewater", "США"], "names: the country apart")
expect(MyShowsFile.Name("Tidewater (2011)").year, 2011, "names: the year apart")
expect(["Tidewater (OVA)", "Tidewater (ZZ)", "(US)", "Tidewater (Part 2)"].map { MyShowsFile.Name($0).base }, ["Tidewater (OVA)", "Tidewater (ZZ)", "(US)", "Tidewater (Part 2)"], "names: anything else is the name")
func made(_ id: String, _ year: Int?, _ countries: String...) -> ImportSyncRule.Candidate {
    .init(id: id, names: ["Tidewater"], isSeries: true, minutes: 40, year: year, countries: countries)
}
expect(match("Tidewater (US)", isSeries: true, 50, twins: true, made("1", 2005, "Великобритания"), made("2", 2011, "США", "Канада")), .found("2"), "match: the country tells namesakes")
expect(match("Tidewater (2011)", isSeries: true, 50, twins: true, made("1", 2005), made("2", 2012)), .found("2"), "match: the year tells namesakes")
expect(match("Tidewater (US)", isSeries: true, 50, made("1", 2005, "Великобритания")), .unsure, "match: only another country's")
expect(match("Tidewater (2011)", isSeries: true, 50, made("1", 1980)), .unsure, "match: only another year's")
expect(match("Tidewater (US)", isSeries: true, 50, made("1", nil)), .found("1"), "match: the page doesn't say, and there's one")
expect(match("Tidewater (US)", isSeries: true, 50, made("1", nil), made("2", nil)), .unsure, "match: the pages don't say, and there are two")
func settled(_ name: String, isSeries: Bool = false, _ minutes: Double, twins: Bool = false, _ found: ImportSyncRule.Candidate...) -> Bool {
    ImportSyncRule.isSettled(name: name, isSeries: isSeries, minutes: minutes, hasNamesakes: twins, among: found)
}
expect(settled("Alpha", 100, found("1", "Alpha", 101)), true, "sync: a film of this name and length: the rest isn't opened")
expect(settled("Alpha", 100, found("1", "Alpha", 130)), false, "sync: another length, looked further")
expect(settled("Alpha", 0, found("1", "Alpha", 101)), false, "sync: the length isn't known, looked further")
expect(settled("Alpha", 100, twins: true, found("1", "Alpha", 101)), false, "sync: two of this name in the file, looked further")
expect(settled("Alpha", isSeries: true, 45, found("1", "Alpha", isSeries: true, 45)), false, "sync: a series may have a namesake")
expect([settled("Tidewater (US)", isSeries: true, 40, made("1", 2011, "США")), settled("Tidewater (2011)", isSeries: true, 40, made("1", 2011)), settled("Tidewater (US)", isSeries: true, 40, made("1", nil))], [true, true, false], "sync: a series the file tells from its namesakes")
expect(ImportSyncRule.isOffered(at(20, 812), among: (1 ... 40).map { at(20, $0) }), false, "sync: episodes numbered through all the seasons")

// MARK: One viewing, in the journal and in the file

expect(MyShowsFile.number("1970-01-01"), 0, "days: the first")
expect(MyShowsFile.number("2026-03-01")! - MyShowsFile.number("2026-02-28")!, 1, "days: no leap year")
expect(MyShowsFile.number("2024-03-01")! - MyShowsFile.number("2024-02-28")!, 2, "days: a leap year")
func seen(_ id: String, _ name: String, _ original: String? = nil, series: Bool = true, siteId: String = "", minutes: Double = 0, on lines: (Int, Int)...) -> SameViewing.Title {
    .init(id: id, isSeries: series, name: name, original: original, siteId: siteId, minutes: minutes, lines: Set(lines.map { .init(item: series ? "1|\($0.0)" : "|", day: $0.1) }))
}
expect(SameViewing.titles(journal: [seen("7", "Маяк", "Tidewater", on: (1, 100))], imported: [seen("a", "Tidewater", on: (1, 100))]), ["a": "7"], "same: by the original name")
expect(SameViewing.titles(journal: [seen("7", "Маяк", "Tidewater", on: (1, 900))], imported: [seen("a", "Tidewater", on: (1, 100))]), ["a": "7"], "same: the title, watched once more later")
expect([SameViewing.isNear(100, 101), SameViewing.isNear(100, 99), SameViewing.isNear(100, 102)], [true, true, false], "same: a day either way")
expect(SameViewing.titles(journal: [seen("7", "Маяк", on: (1, 100))], imported: [seen("a", "Whatever", siteId: "7")]), ["a": "7"], "same: by the number on the site")
expect(SameViewing.titles(journal: [seen("7", "Маяк", on: (1, 100), (2, 101), (3, 102))], imported: [seen("a", "Tidewater", on: (1, 100), (2, 101), (3, 103), (4, 110))]), ["a": "7"], "same: by three episodes on their days")
expect(SameViewing.titles(journal: [seen("7", "Маяк", on: (1, 100), (2, 101))], imported: [seen("a", "Tidewater", on: (1, 100), (2, 101))]), [:], "same: two episodes aren't enough")
expect(SameViewing.titles(journal: [seen("7", "Маяк", on: (1, 100), (2, 101), (3, 102))], imported: [seen("a", "Tidewater", on: (1, 100), (2, 101), (3, 102)), seen("b", "Harbour", on: (1, 100), (2, 101))]), [:], "same: two series could be it")
expect(SameViewing.titles(journal: [seen("7", "Маяк", on: (1, 100), (2, 101), (3, 102)), seen("8", "Порт", on: (1, 100), (2, 101), (3, 102))], imported: [seen("a", "Tidewater", on: (1, 100), (2, 101), (3, 102))]), [:], "same: it could be either of two here")
expect(SameViewing.titles(journal: [seen("7", "Маяк", "Harbour", on: (1, 100), (2, 101), (3, 102))], imported: [seen("a", "Tidewater", on: (1, 100), (2, 101), (3, 102))]), [:], "same: the original name is another")
var whole = seen("a", "Tidewater")
whole.lines = Set((1 ... 60).map { .init(item: "1|\($0)", day: 100) })
expect(SameViewing.titles(journal: [seen("7", "Маяк", on: (1, 100), (2, 100), (3, 100))], imported: [whole]), [:], "same: seasons marked in one go fit anything")
expect(SameViewing.titles(journal: [seen("7", "Маяк", minutes: 20, on: (1, 100), (2, 101), (3, 102))], imported: [seen("a", "Tidewater", minutes: 50, on: (1, 100), (2, 101), (3, 102))]), [:], "same: episodes of another length")
expect(SameViewing.titles(journal: [seen("7", "Кит", "Whale", series: false, minutes: 101, on: (1, 100))], imported: [seen("a", "Whale", series: false, minutes: 100, on: (1, 100))]), ["a": "7"], "same: a film")
expect(SameViewing.titles(journal: [seen("7", "Кит", "Whale", series: false, minutes: 130, on: (1, 100))], imported: [seen("a", "Whale", series: false, minutes: 100, on: (1, 100))]), [:], "same: a film and its remake")
expect(SameViewing.titles(journal: [seen("7", "Кит", series: false, minutes: 100, on: (1, 100))], imported: [seen("a", "Whale", series: false, minutes: 100, on: (1, 100))]), [:], "same: a film isn't told by its day and length")
expect(SameViewing.titles(journal: [seen("7", "Маяк", "Tidewater", on: (1, 100))], imported: [seen("a", "Tidewater", on: (1, 100)), seen("b", "Tidewater (US)", on: (1, 50))]), ["a": "7"], "same: of namesakes, the one watched that day")
expect(SameViewing.titles(journal: [seen("7", "Маяк", "Tidewater", on: (1, 900))], imported: [seen("a", "Tidewater", on: (1, 100)), seen("b", "Tidewater (US)", on: (1, 50))]), [:], "same: of namesakes, none watched that day")

// Told apart by what the site finds.
let whaleHere = seen("7", "Кит", series: false, minutes: 100, on: (1, 100))
let whaleThere = seen("a", "Whale", series: false, minutes: 101, on: (1, 101))
func entry(_ key: String, _ source: SameViewing.Source, _ day: Int, finished: Bool = true, sent: Bool = false) -> SameViewing.Entry {
    .init(key: key, source: source, end: Date(timeIntervalSince1970: Double(day) * 86400), finished: finished, isSent: sent)
}
expect(SameViewing.once([entry("7|", .site, 100), entry("7|", .file, 109)]), [0], "once: a film nine days apart is one line, the site's")
expect(SameViewing.once([entry("7|1|2", .file, 109), entry("7|1|2", .site, 100), entry("7|1|3", .file, 109)]), [1, 2], "once: an episode too, the others stay")
expect(SameViewing.once([entry("7|", .file, 300), entry("7|", .site, 200), entry("7|", .here, 100)]), [2], "once: this app's own first of all")
expect(SameViewing.once([entry("7|", .file, 100), entry("7|", .file, 300)]), [1], "once: twice in the file, the last")
expect(SameViewing.once([entry("7|", .here, 100), entry("7|", .here, 300, finished: false)]), [0], "once: watched to the end rather than left later")
expect(SameViewing.once([entry("7|", .site, 500, sent: true), entry("7|", .file, 100)]), [1], "once: what was sent keeps the file's day")
expect(SameViewing.once([entry("7|", .site, 500, sent: true)]), [0], "once: sent, and the import deleted since")
func paged(_ key: String, _ source: SameViewing.Source, _ hasPage: Bool) -> SameViewing.Entry { .init(key: key, source: source, end: .distantPast, hasPage: hasPage) }
let mixed = [paged("a|", .file, false), paged("7|", .file, true), paged("8|", .site, true), paged("b|1|1", .file, false), paged("9|1|1", .file, true)]
let shownLines = SameViewing.shown(SameViewing.once(mixed), mixed)
expect(shownLines, [1, 2, 4], "shown: the imported only with a page")
expect(HistoryCounts(shownLines.map { .init(titleId: mixed[$0].key, isSeries: $0 == 4, item: "") }).titles, 3, "shown: and counted so")
let onSite = SameViewing.counted(minutes: 100, stands: entry("7|", .site, 100), plays: [])
expect([onSite?.end.timeIntervalSince1970, onSite?.seconds], [8_640_000, 6000], "once: in «Итоги» the file's length on the site's day")
expect(SameViewing.counted(minutes: 100, stands: entry("7|", .here, 100), plays: [(true, 6000)]) == nil, true, "once: watched here, it isn't counted again")
expect(SameViewing.counted(minutes: 100, stands: entry("7|", .here, 100, finished: false), plays: [(false, 2000)])?.seconds, 4000, "once: the rest of one left half-way")

let fifth = EpisodePlace(season: "1", episode: "5"), sixth = EpisodePlace(season: "1", episode: "6")
func known(_ isSeries: Bool, _ places: [EpisodePlace?]) -> Bool { ImportSyncRule.isKnownOnSite(isSeries: isSeries, last: isSeries ? sixth : nil, places: places) }
expect([known(false, []), known(false, [nil])], [false, true], "sync: a film this Mac knows to be on the site")
expect([known(true, []), known(true, [nil]), known(true, [fifth]), known(true, [fifth, sixth])], [false, false, false, true], "sync: a series, no earlier place")
let siteNames = [(name: "Ёлка", isSeries: false), (name: "Маяк", isSeries: true)]
func namesake(_ name: String, _ isSeries: Bool) -> Bool { ImportSyncRule.isNamesake(name, isSeries: isSeries, among: siteNames) }
expect([namesake("елка", false), namesake("Ёлка", true), namesake("Маяк", true), namesake("Порт", false), namesake("", false)], [true, false, true, false, false], "sync: another version of it is in the list")

// MARK: «История» put right by hand

let edited = Date(timeIntervalSince1970: 1000 * 86400)
func dayOf(_ number: Int) -> Date { Date(timeIntervalSince1970: Double(number) * 86400) }
let gone = HistoryEdit.deleted(now: edited)
expect([gone.hides(.here, dayOf(999)), gone.hides(.site, dayOf(999)), gone.hides(.file, dayOf(999))], [true, true, true], "edit: deleted, no other source shows in its place")
expect([gone.hides(.site, dayOf(1001)), gone.hides(.file, dayOf(1001))], [true, true], "edit: nor when the site's list or a file comes later")
expect(gone.hides(.here, dayOf(1001)), false, "edit: watched here once more, it's there")
expect(gone.moved(.site, dayOf(999)), nil, "edit: deleted has no date")
let redated = HistoryEdit(madeAt: edited.timeIntervalSince1970, end: dayOf(500).timeIntervalSince1970)
expect([redated.moved(.here, dayOf(999)), redated.moved(.site, dayOf(1001)), redated.moved(.file, dayOf(999))], [dayOf(500), dayOf(500), dayOf(500)], "edit: the date given, whichever source stands")
expect(redated.moved(.here, dayOf(1001)), nil, "edit: a later viewing here has its own")
expect(redated.hides(.here, dayOf(999)), false, "edit: a date hides nothing")
let again = HistoryEdit.dated(dayOf(600), after: gone, now: dayOf(1002))!
expect([again.hides(.here, dayOf(999)), again.hides(.file, dayOf(999)), again.hides(.here, dayOf(1001))], [true, true, false], "edit: a later viewing dated, what was deleted stays so")
expect(again.moved(.here, dayOf(1001)), dayOf(600), "edit: and the later one has the date given")
expect(HistoryEdit.dated(nil, after: again, now: dayOf(1003))?.hides(.here, dayOf(999)), true, "edit: its date put back, still deleted")
expect(HistoryEdit.dated(nil, after: redated, now: edited), nil, "edit: the date put back")
let late = dayOf(1000).addingTimeInterval(20 * 3600)
expect(HistoryEdit.date(late, hasTime: false, now: dayOf(1100), calendar: gmt), dayOf(1000).addingTimeInterval(12 * 3600), "edit: only the day")
expect([HistoryEdit.date(late, hasTime: true, now: dayOf(1100)), HistoryEdit.date(dayOf(1200), hasTime: true, now: dayOf(1100))], [late, dayOf(1100)], "edit: the time too, never the future")
let editsKept = ["7|1|2": redated, "8||": gone]
expect(try JSONDecoder().decode([String: HistoryEdit].self, from: JSONEncoder().encode(editsKept)), editsKept, "edit: kept in a copy")

// MARK: Two days of one viewing

func twoDays(_ entries: SameViewing.Entry...) -> [DateChoice] { DateChoice.all(entries, calendar: gmt) }
expect([109, 102, 101, 100, 99, 98].map { twoDays(entry("7|", .site, 100), entry("7|", .file, $0)).count }, [1, 1, 0, 0, 0, 1], "dates: more than a day apart")
expect(twoDays(entry("7|", .site, 100), entry("7|", .here, 200), entry("7|", .file, 300)), [DateChoice(key: "7|", isHere: true, mine: dayOf(200), file: dayOf(300))], "dates: this app's own first")
expect(twoDays(entry("7|", .site, 500, sent: true), entry("7|", .file, 100)), [], "dates: the site's day of what was sent says nothing")
expect(twoDays(entry("7|1|5", .site, 100), entry("7|1|4", .file, 50), entry("7|1|5", .file, 100)), [], "dates: of a series the same episode")
expect(twoDays(entry("7|", .site, 100)), [], "dates: only one day is known")
let two = DateChoice(key: "7|", isHere: false, mine: dayOf(100), file: dayOf(109))
expect(two.state(nil), .open, "dates: nothing decided")
expect(two.state(gone), nil, "dates: deleted from «История»")
expect(two.state(redated), .decided(nil), "dates: a date of one's own")
expect([HistoryEdit.Pick.mine, .file].map { two.state(two.edit($0, now: edited)) }, [.decided(.mine), .decided(.file)], "dates: decided")
expect([HistoryEdit.Pick.mine, .file].map { two.edit($0, now: edited).moved(.site, dayOf(100)) }, [dayOf(100), dayOf(109)], "dates: «История» goes by what was chosen")
expect(DateChoice(key: "7|", isHere: false, mine: dayOf(300), file: dayOf(400)).state(two.edit(.file, now: edited)), .decided(.file), "dates: not asked again when a source changes")
func dated(_ id: String, _ isSeries: Bool, _ name: String, _ state: DateChoice.State) -> ImportChoice.Item {
    .init(id: "dates|\(id)", isSeries: isSeries, name: name, detail: "", status: "", day: "2025-01-0\(id)", section: .dates, dates: DateChoice(key: id, isHere: false, mine: dayOf(100), file: dayOf(109)), dateState: state)
}
var days = ImportChoice([dated("1", true, "Alpha", .open), dated("2", false, "Beta", .open), dated("3", false, "Alphabet", .open), dated("4", false, "Alpha", .decided(.file))])
expect([days.section == .dates ? 1 : 0, days.count(.dates)], [1, 3], "dates: counted while not decided")
expect(days.groups.map(\.title), ["Не решено", "Решено"], "dates: the decided stay to be changed")
expect(days.detail(.dates), "3 · решено 1", "dates: the tab adds up with «Все»")
expect(ImportChoice([dated("4", false, "Alpha", .decided(.file))]).detail(.dates), "решено 1", "dates: all decided, it says so")
expect([ReleaseDay.full(dayOf(100), calendar: gmt), ReleaseDay.full(dayOf(0), calendar: gmt)], ["11 апреля 1970", "1 января 1970"], "dates: the year is always there")
(days.filter, days.query) = (.films, "alpha")
expect(days.undecided.map(\.key), ["3"], "dates: for all that's shown, and not decided")
days.setShown(true)
expect(days.chosen, [], "dates: no ticks")
expect(ImportChoice([dated("4", false, "Alpha", .decided(.file))]).sections, [.dates], "dates: all decided, the tab stays")
expect(ImportText.pickAll(3, fromFile: true).hasPrefix("3 записи получат день из файла"), true, "dates: how many change is said")

// MARK: Episodes ticked late

func mark(_ season: Int, _ episode: Int, _ day: Int) -> LateMarks.Mark { .init(place: EpisodePlace(season: season, episode: episode), end: dayOf(day)) }
func lateGroups(_ file: [LateMarks.Mark], _ site: [LateMarks.Mark], _ rules: [LateMarks.Rule] = []) -> [LateMarks.Group] { LateMarks.groups(file: file, site: site, rules: rules, calendar: gmt) }
let lateFile = [mark(1, 1, 900), mark(1, 2, 905), mark(2, 3, 910), mark(2, 4, 910)]
let lateOnes = lateGroups(lateFile, [mark(2, 3, 100)])
expect(lateOnes, [LateMarks.Group(place: EpisodePlace(season: 2, episode: 3), end: dayOf(100), isAccepted: nil, count: 3, first: dayOf(900), last: dayOf(910))], "late: up to the site's last, itself too, none after")
expect(lateGroups([mark(1, 1, 99), mark(1, 2, 100), mark(1, 3, 101), mark(1, 4, 102)], [mark(2, 1, 100)]).map(\.count), [1], "late: a day later isn't")
expect(lateGroups(lateFile, []), [], "late: the site has nothing of it")
expect([LateMarks.place("1", ""), LateMarks.place("0", "3"), LateMarks.place("1", "·9"), LateMarks.place("2", "3")], [nil, nil, nil, EpisodePlace(season: 2, episode: 3)], "late: specials aren't compared")
let twoSeasons = lateGroups(lateFile, [mark(2, 9, 905), mark(1, 9, 100)])
expect(twoSeasons.map(\.count), [2, 2], "late: each by the earliest day it was past by")
let agreed = LateMarks.decided(lateOnes[0], true, [])
func lateMove(_ mark: LateMarks.Mark, _ rules: [LateMarks.Rule]) -> Date? { LateMarks.moved(mark.place, mark.end, rules, calendar: gmt) }
expect(lateFile.map { lateMove($0, agreed) }, [dayOf(100), dayOf(100), dayOf(100), nil], "late: agreed, the site's day")
expect([lateMove(mark(1, 5, 50), agreed), LateMarks.moved(nil, dayOf(900), agreed)], [nil, nil], "late: one watched before keeps its day, so does a special")
let refusedLate = LateMarks.decided(lateOnes[0], false, agreed)
expect([refusedLate.count, lateMove(lateFile[0], refusedLate) == nil ? 1 : 0], [1, 1], "late: another answer replaces the first, the file's days")
expect(lateGroups(lateFile, [mark(2, 3, 100)], refusedLate).map(\.isAccepted), [false], "late: refused, not asked again")
expect(lateGroups(lateFile + [mark(1, 7, 950)], [mark(2, 3, 300)], agreed).map(\.isAccepted), [true], "late: imported again, new ones go by the same answer, whatever the site's day is now")
expect(lateGroups(lateFile + [mark(3, 1, 950)], [mark(3, 1, 400)], agreed).map(\.isAccepted), [true, nil], "late: only what's past the answer is asked about")
expect(LateMarks.decided(lateOnes[0], nil, agreed), [], "late: taken back")
expect(try JSONDecoder().decode([LateMarks.Rule].self, from: JSONEncoder().encode(agreed)), agreed, "late: kept")
let lateTitles = ["7", "8", "9"].map { id in LateTitle(id: id, name: id, path: "", poster: "", file: lateFile.enumerated().map { .init(key: "\(id)|\($0.offset)", mark: $0.element) }, site: [mark(2, 3, 100)]) }
let allLate = LateTitle.open(lateTitles, [:], [:])
let oneLate = LateTitle.decided([allLate[0]], true, [:])
expect(LateTitle.open(lateTitles, oneLate, [:]).map(\.title.id), ["8", "9"], "late: one put right, the rest are still asked about")
let someLate = LateTitle.decided([allLate[1]], false, oneLate)
expect(LateTitle.open(lateTitles, someLate, [:]).map(\.title.id), ["9"], "late: one refused, only that one")
expect(LateTitle.open([lateTitles[0]], [:], ["7|0": redated, "7|1": gone]).map(\.group.count), [1], "late: a date by hand and a deleted line aren't touched")
let manyLate = (0 ..< 14000).map { mark($0 / 100 + 1, $0 % 100 + 1, 900) }
let lateStart = Date()
expect(lateGroups(manyLate, [mark(200, 1, 100)]).map(\.count), [14000], "late: all of a big file")
expect(manyLate.count { lateMove($0, [.init(season: 200, episode: 1, end: 0, isAccepted: true)]) != nil }, 14000, "late: moved, all of a big file")
expect(Date().timeIntervalSince(lateStart) < 2, true, "late: 14 000 episodes in no time")

// MARK: Linked by hand

let handLink = ImportLink(titleId: "7", path: "p", poster: "")
expect(handLink.last(fifth), fifth, "link: the file's episode, while no other is told")
let renumbered = handLink.with(EpisodePlace(season: 2, episode: 1), for: fifth)
expect(renumbered.last(fifth), EpisodePlace(season: 2, episode: 1), "link: the site's number of it")
expect(renumbered.last(EpisodePlace(season: 1, episode: 6)), EpisodePlace(season: 1, episode: 6), "link: a later file went further, it's told anew")
expect([ImportSyncRule.series(last: renumbered.last(fifth), site: EpisodePlace(season: 2, episode: 3), isOnSite: true), ImportSyncRule.series(last: renumbered.last(fifth), site: fifth, isOnSite: true)], [.already, .behind], "link: never back, by the site's numbers")
expect(try JSONDecoder().decode(ImportLink.self, from: JSONEncoder().encode(renumbered)), renumbered, "link: kept")

// MARK: What the file has of a title

expect([InFile.ranges([1, 2, 3, 5]), InFile.ranges([4]), InFile.ranges([])], ["1–3, 5", "4", ""], "in file: runs of numbers")
let mayDay = MyShowsFile.date("2024-05-12"), juneDay = MyShowsFile.date("2024-06-02")
func seen(_ season: String, _ episode: String, _ day: Date?, _ name: String = "") -> InFile.Episode { .init(season: season, episode: episode, name: name, day: day) }
let ofSeries = InFile.series([seen("1", "1", mayDay), seen("1", "2", mayDay), seen("2", "1", mayDay), seen("2", "3", juneDay, "Alpha"), seen("1", "", mayDay, "Beta")], minutes: 24)
expect(ofSeries.summary, "1–2 сезоны, 4 серии, 1 спецвыпуск, по 24 мин · последняя: 2 сезон, 3 серия «Alpha», 2 июня 2024", "in file: a series in short")
expect(ofSeries.seasons, "1 сезон: 1–2 (2 серии), 12 мая 2024\n2 сезон: 1, 3 (2 серии), 12 мая 2024 – 2 июня 2024\nСпецвыпуски: «Beta»", "in file: season by season, the gaps seen")
expect(InFile.series([seen("3", "7", nil)], minutes: 0).summary, "3 сезон, 1 серия · последняя: 3 сезон, 7 серия", "in file: a single episode")
func run(_ season: Int, _ episodes: ClosedRange<Int>) -> [EpisodePlace] { episodes.map { EpisodePlace(season: season, episode: $0) } }
let ofSite = SiteSeasons(run(1, 1 ... 24))
expect([ofSite.summary, ofSite.text], ["1 сезон, 24 серии", "1 сезон: 1–24 (24 серии)"], "on site: one season")
expect(SiteSeasons(run(2, 1 ... 5) + run(1, 1 ... 6)).summary, "1–2 сезоны, 11 серий", "on site: two")
expect(InFile.sameByOrder(run(1, 1 ... 12) + run(2, 1 ... 12), on: run(1, 1 ... 24)), EpisodePlace(season: 1, episode: 24), "by order: the site numbers them through")
expect(InFile.sameByOrder(run(1, 1 ... 12) + run(2, 13 ... 20), on: run(1, 1 ... 12) + run(2, 1 ... 12)), EpisodePlace(season: 2, episode: 8), "by order: the file does")
expect([InFile.sameByOrder(run(1, 2 ... 12), on: run(1, 1 ... 24)), InFile.sameByOrder(run(2, 1 ... 3), on: run(1, 1 ... 24)), InFile.sameByOrder(run(1, 1 ... 12), on: run(1, 1 ... 6)), InFile.sameByOrder([], on: [])], [nil, nil, nil, nil], "by order: gaps, or too few there, no guess")
expect(try JSONDecoder().decode(SiteSeasons.self, from: JSONEncoder().encode(ofSite)), ofSite, "on site: kept")
expect(InFile.film(minutes: 102, day: mayDay).summary, "Фильм, 102 мин · просмотрен 12 мая 2024", "in file: a film")

// MARK: Parts of a series

expect(["Имя [ТВ-2]", "Имя [TV 3]", "Имя [тв–1]", "Имя", "Имя [ТВ-3, часть 2]"].map { SeasonCard.read($0).number }, [2, 3, 1, nil, nil], "season card: the mark")
expect(["Имя [ТВ-2]", "Имя [ТВ-3, часть 2]"].map { SeasonCard.read($0).base }, ["Имя", "Имя"], "season card: the name without it")
func card(_ id: String, _ name: String) -> SeasonCard.Found { .init(titleId: id, path: "p\(id)", poster: "", name: name, details: "") }
let seasonCards = [card("1", "Имя"), card("2", "Имя [ТВ-2]"), card("3", "Другое [ТВ-1]"), card("4", "Имя [ТВ-4]"), card("5", "Просто")]
expect(SeasonCard.groups(seasonCards).map { $0.map(\.titleId) }, [["1", "2", "4"], ["3"]], "season card: of one name, the first may have no mark")
expect(SeasonCard.groups([card("1", "Имя [ТВ-1]"), card("2", "Имя [ТВ-1]"), card("3", "Имя [ТВ-2]")]).map { $0.map(\.titleId) }, [["3"]], "season card: two of one number, neither")
expect(SeasonCard.groups([card("1", "Имя"), card("2", "Имя [ТВ-1]")]).map { $0.map(\.titleId) }, [["2"]], "season card: the marked one is surer")
expect(SeasonCard.of("Alpha", seasonCards, pages: [("2", ["Alpha [TV-2]", "Имя [ТВ-2]"])]).map(\.titleId), ["1", "2", "4"], "season card: known by a page of theirs")
expect(SeasonCard.of("Alpha", seasonCards, pages: [("5", ["Alpha"])]).count, 0, "season card: another title's page says nothing")
expect(SeasonCard.pairs(["1", "2", "3"], SeasonCard.groups(seasonCards)[0]).map(\.season), ["1", "2"], "season card: a season without one is left")
func numbering(_ episodes: ClosedRange<Int>, _ season: Int, _ site: [EpisodePlace]) -> [Int]? { ImportPart.numbering(Array(episodes), season: season, on: site).map { [$0.season, $0.shift] } }
expect(numbering(1 ... 12, 3, run(1, 1 ... 12)), [1, 0], "part: the card's only season")
expect(numbering(1 ... 12, 3, run(3, 1 ... 12)), [3, 0], "part: of its own number")
expect(numbering(13 ... 24, 2, run(1, 1 ... 12)), [1, 12], "part: the file counts through")
expect(numbering(13 ... 24, 2, run(1, 1 ... 24)), [1, 0], "part: so does the site")
expect([numbering(1 ... 13, 2, run(1, 1 ... 12)), numbering(1 ... 2, 3, run(1, 1 ... 2) + run(2, 1 ... 2))], [nil, nil], "part: doesn't fit, the person says")
var secondPart = ImportPart(parent: "s", season: "2", line: nil, name: "Имя [ТВ-2]")
expect(secondPart.onSite("2", "13").episode, "13", "part: as in the file until the card is read")
(secondPart.toSeason, secondPart.shift) = (1, 12)
let partThere = secondPart.onSite("2", "13"), partBack = secondPart.inFile("1", "1"), partSpecial = secondPart.onSite("2", "")
expect([partThere.season, partThere.episode, partBack.season, partBack.episode, partSpecial.season, partSpecial.episode], ["1", "1", "2", "13", "1", ""], "part: there and back")
expect(secondPart.numbered(EpisodePlace(season: 1, episode: 12), as: EpisodePlace(season: 1, episode: 10)).shift, 14, "part: numbered anew")
let filmPart = ImportPart(parent: "s", season: "1", line: "s|1|2", name: "Фильм", minutes: 80)
expect([ImportPart.of("s|1|2", "s", "1", among: [ImportPart(parent: "s", season: "1", line: nil, name: ""), filmPart])?.isFilm, ImportPart.of("s|2|1", "s", "2", among: [secondPart])?.isFilm, ImportPart.of("s|3|1", "s", "3", among: [secondPart, filmPart])?.isFilm], [true, false, nil], "part: whose an episode is")
expect([SeasonCard.fits("Имя [ТВ-2]", last: EpisodePlace(season: 1, episode: 12)), SeasonCard.fits("Имя [ТВ-2]", last: EpisodePlace(season: 2, episode: 1)), SeasonCard.fits("Имя [ТВ-1]", last: EpisodePlace(season: 3, episode: 1)), SeasonCard.fits("Имя", last: nil)], [false, true, true, true], "season card: the first season isn't sent to the second's")
// Two series of the file, one of two seasons on the site.
let pageOfTwo = run(1, 1 ... 12) + run(2, 1 ... 10)
let ownFirst = SeasonPick.Season(season: "1", episodes: Array(1 ... 12)), ownSecond = SeasonPick.Season(season: "1", episodes: Array(1 ... 10))
expect(SeasonPick.initial(ownFirst, on: pageOfTwo, taken: []), 1, "season pick: the same number needn't be asked")
expect(SeasonPick.initial(ownSecond, on: pageOfTwo, taken: Set(run(1, 1 ... 12))), nil, "season pick: another title has it")
expect(SeasonPick.likely(ownSecond, on: pageOfTwo, taken: Set(run(1, 1 ... 12))), 2, "season pick: the free one with as many episodes")
expect(SeasonPick.likely(ownSecond, on: pageOfTwo, taken: Set(run(2, 1 ... 10))), nil, "season pick: no hint at a taken one")
expect(SeasonPick.initial(.init(season: "2", episodes: Array(1 ... 12)), on: run(1, 1 ... 12), taken: []), 1, "season pick: the only one there")
expect(SeasonPick.made(["1": 1], [ownFirst], on: pageOfTwo), nil, "season pick: the same, linked as a whole")
expect(SeasonPick.made(["1": 2], [ownSecond], on: pageOfTwo), [SeasonPick(season: "1", toSeason: 2, shift: 0)], "season pick: another season")
expect(SeasonPick.made(["1": 1], [ownFirst, .init(season: "3", episodes: [1])], on: pageOfTwo), nil, "season pick: a season the site lacks is no reason to split")
expect(SeasonPick.made(["1": 1], [ownFirst, .init(season: "2", episodes: [1])], on: pageOfTwo)?.map(\.season), ["1"], "season pick: one left unsaid stays apart")
expect(SeasonPick.made(["1": 2], [.init(season: "1", episodes: Array(13 ... 22))], on: pageOfTwo), [SeasonPick(season: "1", toSeason: 2, shift: 12)], "season pick: the file counts through")
expect(SeasonPick.places(Array(1 ... 10), in: 2, on: pageOfTwo).isDisjoint(with: Set(run(1, 1 ... 12))), true, "season pick: two titles don't meet")
let begun = [(id: "a", name: "Маяк"), (id: "b", name: "Маяк: Буря"), (id: "c", name: "Ток")]
expect(["Маяк: Буря 2", "Маяк 2", "Маяковский", "Маяк", "Ток 2"].map { SeasonPick.beginning($0, among: begun) }, ["b", "a", nil, nil, nil], "season pick: whose name it goes on from")
expect(ImportSyncRule.furthest([("a", EpisodePlace(season: 1, episode: 12)), ("b", EpisodePlace(season: 2, episode: 3)), ("c", nil)]), "b", "sync: one page, the furthest goes")
let firstSeason = EpisodePlace(season: 1, episode: 12), secondSeason = EpisodePlace(season: 2, episode: 3)
expect([ImportSyncRule.series(last: firstSeason, site: secondSeason, isOnSite: true), ImportSyncRule.series(last: secondSeason, site: firstSeason, isOnSite: true)], [.already, .behind], "sync: an earlier season never moves the page back")
expect([true, false].map { ImportSyncRule.confirms(.agreed, .behind, seen: nil, now: firstSeason, isOurs: $0) }, [true, false], "sync: on from what was sent of the same page")
expect([ImportSyncRule.Answer.already, .declined].map { ImportSyncRule.confirms(.agreed, $0, seen: nil, now: firstSeason, isOurs: true) }, [false, false], "sync: but no more than that")

// Each voice-over has its own seasons.
let voiceNow = Date(timeIntervalSince1970: 1_790_000_000)
let voiceOffers = ["a", "b", "c", "d"].map { SiteVoices.Offer(key: $0) }
/// Asks as the app does; `site`: what each has, nil: an error of its own. The keys asked, in order.
func lookThrough(_ need: SiteVoices.Need, _ offers: [SiteVoices.Offer], _ site: [String: [EpisodePlace]], from start: SiteVoices = SiteVoices(), most: Int = .max) -> (known: SiteVoices, asked: [String]) {
    var (known, asked, failed): (SiteVoices, [String], Set<String>) = (start, [], [])
    while asked.count < most, let next = known.next(need, among: offers, failed: failed) {
        asked.append(next.key)
        if let places = site[next.key] { known.add(next.key, places, now: voiceNow) } else { failed.insert(next.key) }
    }
    return (known, asked)
}
let scattered = ["a": run(3, 1 ... 12) + run(4, 1 ... 12), "b": run(2, 1 ... 12), "c": run(1, 1 ... 10), "d": run(1, 1 ... 12)]
let wanted = EpisodePlace(season: 1, episode: 12)
let throughAll = lookThrough(.mark(wanted), voiceOffers, scattered)
expect(throughAll.asked, ["a", "b", "c", "d"], "voices: the episode only in the last one")
expect(throughAll.known.voice(for: wanted, among: voiceOffers), "d", "voices: the mark goes with the one that has it")
expect(Set(throughAll.known.places.map(\.season)), [1, 2, 3, 4], "voices: the seasons of all of them")
expect(lookThrough(.places(Set(run(1, 1 ... 2))), voiceOffers, scattered).asked, ["a", "b", "c"], "voices: no more than needed")
expect(lookThrough(.season(2), voiceOffers, scattered).asked, ["a", "b"], "voices: until the season is seen")
expect(lookThrough(.places([]), voiceOffers, scattered).asked, [], "voices: nothing needed, nothing asked")
let inNone = lookThrough(.mark(EpisodePlace(season: 9, episode: 1)), voiceOffers, scattered)
expect([inNone.known.isWhole(voiceOffers), inNone.known.voice(for: EpisodePlace(season: 9, episode: 1), among: voiceOffers) == nil], [true, true], "voices: in none of them")
let cutShort = lookThrough(.mark(wanted), voiceOffers, scattered, most: 2)
expect([cutShort.known.count(voiceOffers), cutShort.known.isWhole(voiceOffers) ? 1 : 0], [2, 0], "voices: stopped, or refused, in the middle")
expect(lookThrough(.mark(wanted), voiceOffers, scattered, from: cutShort.known).asked, ["c", "d"], "voices: goes on from there")
let withError = lookThrough(.mark(wanted), voiceOffers, scattered.filter { $0.key != "b" })
expect([withError.known.voice(for: wanted, among: voiceOffers) == "d", withError.known.isWhole(voiceOffers)], [true, false], "voices: one gives no answer")
let closedLast = SiteVoices.ordered([.init(key: "p", isClosed: true), .init(key: "a"), .init(key: "b"), .init(key: "c")], first: ["c", "p"])
expect(closedLast.map(\.key), ["c", "a", "b", "p"], "voices: the title's own first, the closed last")
let onlyClosed = lookThrough(.mark(wanted), closedLast, ["p": run(1, 1 ... 12), "a": [], "b": run(1, 1 ... 3), "c": []])
expect([onlyClosed.known.voice(for: wanted, among: closedLast) == nil, onlyClosed.known.places.contains(wanted)], [true, true], "voices: only in a Premium one: it's there, but can't be marked")
expect(SiteVoices.ordered(voiceOffers, first: ["c"]).first { throughAll.known.has(EpisodePlace(season: 1, episode: 5), in: $0.key) }?.key, "c", "voices: of those that have it, the title's own")
expect(throughAll.known.fresh(.season(9), among: voiceOffers, now: voiceNow.addingTimeInterval(90000)), SiteVoices(), "voices: asked anew after a day for what was wanting")
expect(throughAll.known.fresh(.mark(wanted), among: voiceOffers, now: voiceNow.addingTimeInterval(9_000_000)), throughAll.known, "voices: what was found stays found")
var gappy = SiteVoices()
gappy.add("a", run(1, 1 ... 3) + run(1, 5 ... 6), now: voiceNow)
expect([3, 4, 5, 7].map { gappy.has(EpisodePlace(season: 1, episode: $0), in: "a") }, [true, false, true, false], "voices: a gap stays one")
expect(try JSONDecoder().decode(SiteVoices.self, from: JSONEncoder().encode(gappy)), gappy, "voices: kept")
expect([SiteSeasons(run(3, 1 ... 2)).title, SiteSeasons(run(3, 1 ... 2), isWhole: true).title], ["В просмотренных озвучках", "На сайте"], "voices: not all seen is said")
expect(try JSONDecoder().decode(SiteSeasons.self, from: Data(#"{"seasons":[]}"#.utf8)).isWhole, nil, "voices: what an earlier build kept is read")
expect([ImportPart.doubt(1, linked: 3, there: [1, 3]) != nil, ImportPart.doubt(1, linked: 3, there: [3, 4]) != nil, ImportPart.doubt(2, linked: 2, there: [1, 2]) != nil], [true, false, false], "voices: a season linked to another number")
expect(SiteSeasons.out([("1 сезон 2 серия", "26 ноября 2025"), ("2 сезон 1 серия", "1 января 2090"), ("?", "")], now: voiceNow), [1], "voices: the schedule tells what came out")

// Many seasons of the file, one on the site.
func own(_ season: String, _ episodes: ClosedRange<Int>) -> SeasonPick.Season { .init(season: season, episodes: Array(episodes)) }
let inOneRun = SeasonPick.run([own("1", 1 ... 32), own("2", 1 ... 21), own("3", 1 ... 18)], on: run(1, 1 ... 71))
expect(inOneRun?.map(\.shift), [0, -32, -53], "in a row: each season goes on from the last")
expect(SeasonPick.run([own("1", 1 ... 32), own("2", 33 ... 53)], on: run(1, 1 ... 60))?.map(\.shift), [0, 0], "in a row: the file counts through too")
expect(SeasonPick.run([own("0", 1 ... 3), own("1", 1 ... 5), own("2", 1 ... 5)], on: run(1, 1 ... 10))?.map(\.season), ["1", "2"], "in a row: specials don't shift it")
let gapped = SeasonPick.Season(season: "1", episodes: [1, 2, 4])
expect([SeasonPick.run([own("1", 1 ... 32), own("2", 1 ... 21)], on: run(1, 1 ... 40)), SeasonPick.run([gapped, own("2", 1 ... 2)], on: run(1, 1 ... 9)), SeasonPick.run([own("1", 1 ... 3), own("3", 1 ... 3)], on: run(1, 1 ... 9)),
        SeasonPick.run([own("1", 1 ... 3), own("2", 1 ... 3)], on: run(1, 1 ... 3) + run(2, 1 ... 3)), SeasonPick.run([own("1", 1 ... 3)], on: run(1, 1 ... 9))].allSatisfy { $0 == nil }, true, "in a row: too many, a gap, a season missing, seasons there, one season: not offered")
expect(SeasonPick.initial(own("2", 1 ... 21), on: run(1, 1 ... 71), taken: []), nil, "season pick: a later season isn't put on the first episodes by itself")
expect(numbering(1 ... 21, 2, run(1, 1 ... 71)), nil, "part: nor by the check")
var rowPart = ImportPart(parent: "s", season: ImportPart.all, line: nil, name: "Имя", toSeason: 1, run: inOneRun)
expect([rowPart.onSite("2", "1").episode, rowPart.onSite("3", "18").episode, rowPart.onSite("2", "").season], ["33", "71", "1"], "in a row: numbered as on the site")
expect([rowPart.takes("s|2|1", "2"), rowPart.takes("s|4|1", "4")], [true, false], "in a row: a new season is told anew")
expect(["s|2|5", "s|2|5#2", "s|1||Имя|два", "t|2|5"].map { ImportPart.origin($0, "s").map { "\($0.season)-\($0.episode)" } }, ["2-5", "2-5", "1-", nil], "in a row: the file's numbers by the key")
expect(try JSONDecoder().decode(ImportPart.self, from: JSONEncoder().encode(rowPart)), rowPart, "in a row: kept")
expect(try JSONDecoder().decode(ImportPart.self, from: Data(#"{"parent":"s","season":"2","name":"Имя","toSeason":1,"shift":0}"#.utf8)).run, nil, "in a row: what an earlier build kept is read")

var splitFile = shows
if let whole = splitFile.titles.first(where: { title in title.isSeries && splitFile.episodes.contains { $0.titleKey == title.key && !$0.episode.isEmpty } }), let one = splitFile.episodes.first(where: { $0.titleKey == whole.key && !$0.episode.isEmpty }) {
    let before = splitFile
    let asFilm = ImportPart(parent: whole.key, season: one.season, line: one.key, name: "Фильм", minutes: 80)
    var asSeason = ImportPart(parent: whole.key, season: one.season, line: nil, name: "Имя [ТВ-9]")
    asSeason.toSeason = 9
    splitFile.split([asSeason, asFilm])
    expect(splitFile.episodes.map(\.key), before.episodes.map(\.key), "split: no line is lost or doubled")
    expect(splitFile.episodes.filter { $0.titleKey == asFilm.id }.map(\.key), [one.key], "split: the film is that one episode")
    expect(splitFile.titles.first { $0.key == asFilm.id }.map { "\($0.isSeries) \($0.minutes) \($0.day)" }, "false 80.0 \(one.day)", "split: a film with its own day")
    expect(splitFile.episodes.contains { $0.titleKey == whole.key && $0.season == one.season }, false, "split: the rest of the season is the season's")
    expect(splitFile.episodes.filter { $0.titleKey == asSeason.id }.allSatisfy { $0.season == "9" }, true, "split: numbered as on the site")
    expect(splitFile.episodes.filter { $0.titleKey == whole.key }.count, before.episodes.filter { $0.titleKey == whole.key && $0.season != one.season }.count, "split: other seasons stay")
    var second = before
    second.split([asSeason, asFilm])
    expect(second, splitFile, "split: another import is split the same way")
} else { expect(false, true, "split: the sample has a series") }
expect(try JSONDecoder().decode(ImportPart.self, from: JSONEncoder().encode(secondPart)), secondPart, "part: kept")

func compared(_ journal: [SameViewing.Title], _ imported: [SameViewing.Title], _ answers: [String: [String]] = [:]) -> SameViewing.Outcome {
    SameViewing.compare(journal: journal, imported: imported, answers: answers)
}
func ask(_ name: String, series: Bool = false) -> SameViewing.Question { .init(name: name, isSeries: series) }
let (askWhale, askShark) = (ask("Whale"), ask("Shark"))
expect(compared([whaleHere], [whaleThere]), .init(same: [:], questions: [askWhale]), "same: two lines until the site answers")
expect(compared([whaleHere], [whaleThere], [askWhale.key: ["5", "7"]]), .init(same: ["a": "7"]), "same: found by the file's name")
expect(compared([whaleHere], [whaleThere], [askWhale.key: ["5"]]), .init(), "same: not among the found, and not asked again")
expect(compared([whaleHere], [whaleThere], [askWhale.key: []]), .init(), "same: nothing found, and not asked again")
expect(compared([seen("7", "Кит", series: false, minutes: 100, on: (1, 103))], [whaleThere]), .init(), "same: another day isn't asked about")
expect(compared([seen("7", "Кит", series: false, minutes: 130, on: (1, 100))], [whaleThere]), .init(), "same: another length isn't asked about")
expect(compared([seen("7", "Кит", series: false, on: (1, 100))], [whaleThere], [askWhale.key: ["7"]]).same, ["a": "7"], "same: a mark without a length")
expect(compared([seen("7", "Кит", "Orca", series: false, minutes: 100, on: (1, 100))], [whaleThere]), .init(), "same: the original name is known and another")
expect(compared([seen("7", "Кит", on: (1, 100))], [whaleThere]), .init(), "same: a series isn't a film")
let sharkThere = seen("b", "Shark", series: false, minutes: 99, on: (1, 100))
expect(compared([whaleHere], [whaleThere, sharkThere], [askWhale.key: ["7"]]), .init(same: [:], questions: [askShark]), "same: another that day isn't answered yet")
expect(compared([whaleHere], [whaleThere, sharkThere], [askWhale.key: ["7"], askShark.key: ["8"]]).same, ["a": "7"], "same: the other is something else")
expect(compared([whaleHere], [whaleThere, sharkThere], [askWhale.key: ["7"], askShark.key: ["7"]]), .init(), "same: both names find it")
let sharkHere = seen("8", "Акула", series: false, minutes: 100, on: (1, 100))
expect(compared([whaleHere, sharkHere], [whaleThere], [askWhale.key: ["7", "8"]]), .init(), "same: the name finds two watched that day")
expect(compared([whaleHere, sharkHere], [whaleThere, sharkThere], [askWhale.key: ["7"], askShark.key: ["8"]]).same, ["a": "7", "b": "8"], "same: two films of a day")
let wave = [seen("a", "Tidewater (US)", on: (1, 100)), seen("b", "Tidewater", on: (1, 100))]
expect(compared([seen("7", "Маяк", on: (1, 100))], wave).questions, [ask("Tidewater", series: true)], "same: namesakes are one question")
expect(compared([seen("7", "Маяк", on: (1, 100))], wave, [ask("Tidewater", series: true).key: ["7"]]), .init(), "same: either of the namesakes")
expect(compared([seen("7", "Маяк", on: (1, 100))], [wave[0]], [ask("Tidewater", series: true).key: ["7"]]).same, ["a": "7"], "same: a series by one episode")
expect(SameViewing.answer([.init(id: "1", name: "Кит", isSeries: false), .init(id: "2", name: "Кит", isSeries: true), .init(id: "3", name: "Порт")], isSeries: false), ["1", "3"], "same: the kind asked for, or not said")
expect(SameViewing.answer([.init(id: "1", name: "Кит", isSeries: false), .init(id: "2", name: "кит", isSeries: false), .init(id: "3", name: "Порт", isSeries: false)], isSeries: false), ["3"], "same: namesakes on the site")
expect(SameViewing.answer((1 ... 9).map { .init(id: "\($0)", name: "Имя \($0)", isSeries: false) }, isSeries: false), ["1", "2", "3", "4", "5"], "same: the likeliest only")

// The import has a shelf too.
_ = ["viewings", "select_positions", "shelved_viewings", "shelved_select_positions", "accounts"].map { sql("DELETE FROM \($0)") }
func bring(_ id: String, _ sync: String) -> [String] {
    sql("INSERT INTO imported_titles VALUES (?, 1, 'Имя', 'Смотрю', 4.5, 50.0, 3, '', '7', '/a', '/p', ?, '2|4', '3|1')", [id, sync])
        + sql("INSERT INTO imported_episodes VALUES (?, ?, '3', '1', 'Огонь', '2026-03-01', NULL)", [id + "|3|1", id])
}
let importedRow = "SELECT quote(id) || quote(isSeries) || quote(name) || quote(status) || quote(rating) || quote(minutes) || quote(\"left\") || quote(day) || quote(titleId) || quote(path) || quote(poster) || quote(sync) || quote(sitePlace) || quote(keptPlace) FROM imported_titles UNION ALL SELECT quote(id) || quote(title) || quote(season) || quote(episode) || quote(name) || quote(day) || quote(rating) FROM imported_episodes"
expect(signIn("1") + bring("series|a", "behind"), [], "imports: one account's")
let firstImport = sql(importedRow)
expect(firstImport.count, 2, "imports: a title and an episode")
expect(signIn("2") + sql(importedRow), [], "imports: another account has none of it")
expect(sql(AccountShelf.othersTitles), ["7"], "imports: what others have isn't forgotten")
expect(bring("series|a", "left"), [], "imports: the same file for another")
expect(signIn("1") + sql(importedRow), firstImport, "imports: back, with the answers given")
expect(signIn("2") + sql("SELECT sync FROM imported_titles"), ["left"], "imports: each its own answers")
_ = ["imported_titles", "imported_episodes", "shelved_imported_titles", "shelved_imported_episodes", "accounts"].map { sql("DELETE FROM \($0)") }
expect(bring("series|a", "") + putAway(for: "1") + bring("series|b", "sent") + AccountShelf.claim.flatMap { sql($0.sql, $0.accounts) }, [], "imports: from before accounts, taken")
expect(sql("SELECT id || sync FROM imported_titles ORDER BY id") + sql("SELECT COUNT(*) FROM shelved_imported_titles"), ["series|a", "series|bsent", "0"], "imports: beside its own")

// Another day for all of a day's episodes.
expect(HistoryEdit.date(moment(12, 8, 21, 31), on: moment(12, 1), hasTime: true, now: moment(12, 9), calendar: moscow), moment(12, 1, 21, 31), "redate a day: the time stays")
expect(HistoryEdit.date(moment(12, 8, 21, 31), on: moment(12, 1, 7), hasTime: false, now: moment(12, 9), calendar: moscow), moment(12, 1, 12), "redate a day: noon when it isn't known")
expect(HistoryEdit.date(moment(12, 8, 21, 31), on: moment(12, 9), hasTime: true, now: moment(12, 9, 10), calendar: moscow), moment(12, 9, 10), "redate a day: not the future")

// The calendar.
func monthOf(_ year: Int, _ month: Int) -> MonthGrid { MonthGrid(of: moscow.date(from: DateComponents(year: year, month: month, day: 15))!, calendar: moscow) }
func numbers(_ grid: MonthGrid) -> [Int?] { grid.days.map { $0.map { moscow.component(.day, from: $0) } } }
expect(numbers(monthOf(2026, 12)).firstIndex(of: 1), 1, "calendar: the 1st of December 2026 is a Tuesday")
expect(numbers(monthOf(2026, 2)).firstIndex(of: 1), 6, "calendar: a month from a Sunday starts in the last column")
expect(numbers(monthOf(2027, 2)).firstIndex(of: 1), 0, "calendar: a month from a Monday")
expect([monthOf(2024, 2), monthOf(2026, 2), monthOf(2026, 12)].map { $0.days.compactMap { $0 }.count }, [29, 28, 31], "calendar: a leap year")
expect(monthOf(2026, 8).days.count, 42, "calendar: always six weeks")
expect(monthOf(2026, 12).title(moscow), "Декабрь 2026", "calendar: its name")
let calendarNow = moment(12, 9, 18)
expect([moment(12, 9), moment(12, 9, 23), moment(12, 10)].map { MonthGrid.isAvailable($0, now: calendarNow, calendar: moscow) }, [true, true, false], "calendar: not a day ahead")
expect(MonthGrid.isAvailable(moscow.date(from: DateComponents(year: 2011, month: 12, day: 31))!, now: calendarNow, calendar: moscow), false, "calendar: from 2012")
expect([monthOf(2026, 12).moved(1, now: calendarNow, calendar: moscow), monthOf(2012, 1).moved(-1, now: calendarNow, calendar: moscow)], [nil, nil], "calendar: no months to go to")
expect(monthOf(2026, 1).moved(-1, now: calendarNow, calendar: moscow), moscow.date(from: DateComponents(year: 2025, month: 12, day: 1)), "calendar: over the year's border")
expect(MonthGrid.moved(moment(3, 1, 12), by: -1, now: calendarNow, calendar: moscow), moment(2, 28, 12), "calendar: an arrow over the month's border")
expect(MonthGrid.moved(moment(12, 7), by: 7, now: calendarNow, calendar: moscow), calendarNow, "calendar: no further than today")
expect(MonthGrid.moved(calendarNow, by: 1, now: calendarNow, calendar: moscow), calendarNow, "calendar: today is the last")
expect(ReleaseDay.long(moment(12, 8), calendar: moscow), "Вторник, 8 декабря 2026", "calendar: the day in words")

print(failures == 0 ? "✓ \(checks) checks passed" : "\(failures) of \(checks) checks failed")
exit(failures == 0 ? 0 : 1)
