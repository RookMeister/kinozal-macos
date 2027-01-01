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

// The poster on a title's page.
expect(LayoutMath.titlePoster(page: 880, most: 320), 229, "narrow page: a quarter of it")
expect(LayoutMath.titlePoster(page: 1470, most: 320), 320, "wide page: no wider than its size")
expect(LayoutMath.titlePoster(page: 0, most: 320), 320, "page not measured yet")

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

// When a season's schedule is read again: once a day.
func read(_ days: [Double], at readAt: Double?) -> SeasonAiring {
    .init(season: 2, episodes: days.enumerated().map { aired(2, $0 + 1, $1) }, readAt: readAt.map(day))
}
expect(read([-7, 8], at: -1).isOutdated(season: 2, now: today), true, "an episode is ahead: its day may have moved")
expect(read([-7, 8], at: 0).isOutdated(season: 2, now: today), false, "an episode is ahead, read today")
expect(read([-14, -7], at: -1).isOutdated(season: 2, now: today), true, "nothing ahead, read yesterday")
expect(read([-14, -7], at: 0).isOutdated(season: 2, now: today), false, "nothing ahead, read today")
expect(read([], at: 0).isOutdated(season: 2, now: today), false, "no dates at all, read today")
expect(read([-7], at: nil).isOutdated(season: 2, now: today), true, "kept by an earlier version")
expect(read([8], at: 0).isOutdated(season: 3, now: today), true, "another season")
expect(try? JSONDecoder().decode(SeasonAiring.self, from: Data(#"{"season":2,"episodes":[]}"#.utf8)), SeasonAiring(season: 2, episodes: []), "what an earlier version kept is read")

// «N сезон M серия».
expect(EpisodePlace("1 сезон 7 серия (Дубляж)"), EpisodePlace(season: 1, episode: 7), "a card's line")
expect(EpisodePlace("Дубляж"), nil, "a film's line")
expect(EpisodePlace("2020: 12СЕЗОН\u{A0} 105Серия"), EpisodePlace(season: 12, episode: 105), "another number before, any case and spaces")
expect(EpisodePlace("2 сезон"), nil, "no episode")
expect(EpisodePlace("2 сезон 5 эпизод"), nil, "another word")
expect(EpisodePlace(""), nil, "an empty line")
expect(EpisodePlace(season: "1", episode: "Спецвыпуск"), nil, "no number in one of them")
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
expect(ReleaseDay.parse("Выйдет 12  Декабря 2026г.", calendar: dates), december, "a day inside a line")
expect(ReleaseDay.parse("декабря 2026", calendar: dates), nil, "no day")
expect(ReleaseDay.parse("12 брюмера 2026", calendar: dates), nil, "not a month")
expect(ReleaseDay.parse("", calendar: dates), nil, "no date")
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

// The episode a series opens at: by «История» alone.
func seenAt(_ season: Int, _ episode: Int, _ day: Double, acting: String = "") -> LastEpisode {
    LastEpisode(season: "\(season)", episode: "\(episode)", acting: acting, endedAt: day * 86400)
}
func lastSeen(here: [LastEpisode] = [], site: [LastEpisode] = [], file: [LastEpisode] = []) -> LastEpisode? {
    LastEpisode.last(here: here, site: site, file: file, calendar: utc)
}
expect(lastSeen(), nil, "opens at: nothing in the history, from the first")
expect(lastSeen(here: [seenAt(1, 5, 10.5, acting: "1"), seenAt(1, 2, 11.5, acting: "2")]), seenAt(1, 2, 11.5, acting: "2"), "opens at: the last watched here, not the furthest")
expect(lastSeen(here: [seenAt(1, 5, 10.5)], site: [seenAt(1, 8, 12)]), seenAt(1, 8, 12), "opens at: watched elsewhere since")
expect(lastSeen(here: [seenAt(1, 5, 10.5)], site: [seenAt(1, 8, 10)]), seenAt(1, 5, 10.5), "opens at: the site's line is older")
expect(lastSeen(here: [seenAt(1, 5, 10.5)], file: [seenAt(1, 8, 20)]), seenAt(1, 5, 10.5), "opens at: a file doesn't move what's watched here")
expect(lastSeen(site: [seenAt(2, 7, 10)], file: [seenAt(2, 6, 10.5), seenAt(2, 8, 10.5), seenAt(1, 9, 10.5)]), seenAt(2, 8, 10.5), "opens at: the furthest of the last day")
expect(lastSeen(file: [seenAt(2, 8, 5), seenAt(1, 3, 9)]), seenAt(1, 3, 9), "opens at: the last day of a file")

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
sqlite3_exec(shelfDb, AccountShelf.schema + AccountShelf.importSchema + AccountShelf.pastSchema, nil, nil, nil)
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
// Two accounts can have a line with the same id.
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
func find(_ query: String, _ names: [String], _ episode: String...) -> Bool {
    let (search, title) = (HistorySearch(query)!, HistorySearch.Words(names))
    return search.finds(title) || search.finds(.init(episode), of: title)
}
expect(find("ЕЖИК", ["Ёжик в тумане"]), true, "search: case, and ё as е")
expect(find("  тумане   ёжик ", ["Ёжик в тумане"]), true, "search: words in any order, spaces")
expect(find("river", ["Река", "The Long River"]), true, "search: the original name")
expect(find("onepart", ["One-Part Story!"]), true, "search: written together")
expect(find("кот", ["Наш котёл"]), true, "search: inside a word")
expect(find("шко", ["Наш котёл"]), false, "search: not across two short words")
expect(find("ёжик река", ["Ёжик в тумане"]), false, "search: every word has to be there")
expect(find("переправа", ["Река"], "Переправа"), true, "search: only an episode's name")
expect(find("река переправа", ["Река"], "Переправа"), true, "search: of the title and of the episode")
expect([HistorySearch("") == nil, HistorySearch(" - ") == nil], [true, true], "search: nothing to look for")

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
    Recap.joined(journal: [mark("film", date(2026, 12, 23), 100), play("film", date(2026, 12, 20), 30)], fromFile: [play("film", date(2025, 7, 1), 100)]).map(\.seconds),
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

// MARK: How much there is in «История»

func line(_ title: String, _ item: String? = nil) -> HistoryCounts.Line { .init(titleId: title, isSeries: item != nil, item: item ?? "") }
expect([0, 7, 999, 1000, 14254, 1_000_000, -1500].map(\.grouped), ["0", "7", "999", "1\u{A0}000", "14\u{A0}254", "1\u{A0}000\u{A0}000", "-1\u{A0}500"], "numbers: thousands apart")
let counts = HistoryCounts([line("a", "1|1"), line("a", "1|2"), line("a", "1|2"), line("b", "1|1"), line("f"), line("f"), line("g")])
expect([counts.viewings, counts.series, counts.episodes, counts.films, counts.titles], [7, 2, 3, 2, 4], "history: a title counts once, so does an episode watched twice")
expect([counts.text, counts.seriesText, counts.filmsText, counts.foundText], ["7 просмотров · 2 сериала · 2 фильма", "2 сериала · 3 серии", "2 фильма", "Найдено: 2 сериала, 2 фильма"], "history: how much of what")
expect([HistoryCounts().text, HistoryCounts([line("f")]).text, HistoryCounts([line("a", "1|1")]).filmsText], [nil, "1 просмотр · 1 фильм", nil], "history: nothing said of what there's none of")

var gmt = Calendar(identifier: .gregorian)
gmt.timeZone = TimeZone(identifier: "GMT")!
let fourYears = DateInterval(start: date(2023, 1, 1), end: date(2027, 1, 1))
expect(Recap.bar(.all, fourYears, calendar: utc), .year, "recap: many years are shown by year")
expect(Recap.bar(.all, DateInterval(start: date(2025, 1, 1), end: date(2027, 1, 1)), calendar: utc), .month, "recap: two years by month")
expect(Recap.longestDay([date(2026, 1, 1): 90000, date(2026, 1, 2): 7200, date(2026, 1, 3): 3600])?.day, date(2026, 1, 2), "recap: marked in one go is no long day")

// MARK: One line for each film and episode

func dayOf(_ number: Int) -> Date { Date(timeIntervalSince1970: Double(number) * 86400) }
func entry(_ key: String, _ source: OneViewing.Source, _ day: Int, finished: Bool = true, over: Bool = false) -> OneViewing.Entry {
    .init(key: key, source: source, end: dayOf(day), finished: finished, isOverSite: over)
}
expect(OneViewing.once([entry("7|", .site, 100), entry("7|", .file, 109)]), [0], "once: a film nine days apart is one line, the site's")
expect(OneViewing.once([entry("7|", .file, 300), entry("7|", .site, 200), entry("7|", .here, 100)]), [2], "once: this app's own first of all")
expect(OneViewing.once([entry("7|", .file, 100), entry("7|", .file, 300)]), [1], "once: twice in the file, the last")
expect(OneViewing.once([entry("7|", .here, 100), entry("7|", .here, 300, finished: false)]), [0], "once: watched to the end rather than left later")
expect(OneViewing.once([entry("7|", .site, 500), entry("7|", .file, 100, over: true)]), [1], "once: the file's day where the site only has that of its mark")
let onSite = OneViewing.counted(minutes: 100, stands: entry("7|", .site, 100), plays: [])
expect([onSite?.end.timeIntervalSince1970, onSite?.seconds], [8_640_000, 6000], "once: in «Итоги» the file's length on the site's day")
expect(OneViewing.counted(minutes: 100, stands: entry("7|", .here, 100), plays: [(true, 6000)]) == nil, true, "once: watched here, it isn't counted again")
expect(OneViewing.counted(minutes: 100, stands: entry("7|", .here, 100, finished: false), plays: [(false, 2000)])?.seconds, 4000, "once: the rest of one left half-way")

// MARK: «История» put right by hand

let edited = Date(timeIntervalSince1970: 1000 * 86400)
let gone = HistoryEdit.deleted(now: edited)
expect([gone.hides(.here, dayOf(999)), gone.hides(.site, dayOf(999)), gone.hides(.file, dayOf(999))], [true, true, true], "edit: deleted, no other source shows in its place")
expect(gone.hides(.here, dayOf(1001)), false, "edit: watched here once more, it's there")
let redated = HistoryEdit(madeAt: edited.timeIntervalSince1970, end: dayOf(500).timeIntervalSince1970)
expect([redated.moved(.here, dayOf(999)), redated.moved(.site, dayOf(1001)), redated.moved(.file, dayOf(999))], [dayOf(500), dayOf(500), dayOf(500)], "edit: the date given, whichever source stands")
expect(redated.moved(.here, dayOf(1001)), nil, "edit: a later viewing here has its own")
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


// The viewings from a file have a shelf too, and so has what's left of the import.
_ = ["viewings", "select_positions", "shelved_viewings", "shelved_select_positions", "accounts"].map { sql("DELETE FROM \($0)") }
func bring(_ id: String, _ standing: String) -> [String] {
    sql("INSERT INTO past_viewings VALUES (?, '7', '/a', 'Имя', 'Name', '/p', 1, '3', '1', 'Огонь', 86400.0, 0, 50.0, ?)", [id, standing])
        + sql("INSERT INTO imported_titles VALUES (?, 1, 'Имя', 'Смотрю', 4.5, 50.0, 3, '', '7', '/a', '/p', '', '2|4', '3|1')", [id])
        + sql("INSERT INTO imported_episodes VALUES (?, 'a', '3', '1', 'Огонь', '2026-03-01', NULL)", [id])
}
let pastRow = "SELECT quote(id) || quote(titleId) || quote(path) || quote(name) || quote(fileName) || quote(poster) || quote(isSeries) || quote(season) || quote(episode) || quote(caption) || quote(endedAt) || quote(isSiteDay) || quote(minutes) || quote(standing) FROM past_viewings"
let formerRows = "SELECT id || day || sitePlace FROM imported_titles UNION ALL SELECT id || day FROM imported_episodes"
expect(signIn("1") + bring("a|3|1", "over"), [], "past: one account's")
let (firstPast, firstFormer) = (sql(pastRow), sql(formerRows))
expect([firstPast.count, firstFormer.count], [1, 2], "past: a viewing, and what it came from")
expect(signIn("2") + sql(pastRow) + sql(formerRows), [], "past: another account has none of it")
expect(signIn("1") + sql(pastRow) + sql(formerRows), firstPast + firstFormer, "past: back as it was")

// Another day for all of a day's episodes.
expect(HistoryEdit.date(moment(12, 8, 21, 31), on: moment(12, 1), hasTime: true, now: moment(12, 9), calendar: moscow), moment(12, 1, 21, 31), "redate a day: the time stays")
expect(HistoryEdit.date(moment(12, 8, 21, 31), on: moment(12, 1, 7), hasTime: false, now: moment(12, 9), calendar: moscow), moment(12, 1, 12), "redate a day: noon when it isn't known")

// The calendar.
func monthOf(_ year: Int, _ month: Int) -> MonthGrid { MonthGrid(of: moscow.date(from: DateComponents(year: year, month: month, day: 15))!, calendar: moscow) }
func numbers(_ grid: MonthGrid) -> [Int?] { grid.days.map { $0.map { moscow.component(.day, from: $0) } } }
expect(numbers(monthOf(2026, 12)).firstIndex(of: 1), 1, "calendar: the 1st of December 2026 is a Tuesday")
expect(numbers(monthOf(2026, 2)).firstIndex(of: 1), 6, "calendar: a month from a Sunday starts in the last column")
expect([monthOf(2024, 2), monthOf(2026, 2), monthOf(2026, 12)].map { $0.days.compactMap { $0 }.count }, [29, 28, 31], "calendar: a leap year")
expect(monthOf(2026, 8).days.count, 42, "calendar: always six weeks")
expect(monthOf(2026, 12).title(moscow), "Декабрь 2026", "calendar: its name")
let calendarNow = moment(12, 9, 18)
expect([moment(12, 9), moment(12, 9, 23), moment(12, 10)].map { MonthGrid.isAvailable($0, now: calendarNow, calendar: moscow) }, [true, true, false], "calendar: not a day ahead")
expect([monthOf(2026, 12).moved(1, now: calendarNow, calendar: moscow), monthOf(2012, 1).moved(-1, now: calendarNow, calendar: moscow)], [nil, nil], "calendar: no months to go to")
expect(MonthGrid.moved(moment(3, 1, 12), by: -1, now: calendarNow, calendar: moscow), moment(2, 28, 12), "calendar: an arrow over the month's border")
expect(MonthGrid.moved(moment(12, 7), by: 7, now: calendarNow, calendar: moscow), calendarNow, "calendar: no further than today")
expect(ReleaseDay.long(moment(12, 8), calendar: moscow), "Вторник, 8 декабря 2026", "calendar: the day in words")

// The history on several devices: made-up viewings, a database for each, and a folder of files on a disk, each device
// writing only its own.
let diskKey = HistoryFiles.Key("0123-4567-89ab-cdef")!
final class SyncDisk { var files: [String: Data] = [:] }

final class SyncDevice {
    let name: String
    var settings: [SyncJournal.Setting: [String: [String: Double]]] = [:]
    private var db: OpaquePointer?

    init(_ name: String, account: String = "7") {
        self.name = name
        sqlite3_open(":memory:", &db)
        sqlite3_exec(db, """
        CREATE TABLE viewings (id TEXT NOT NULL PRIMARY KEY, titleId TEXT NOT NULL, path TEXT NOT NULL, name TEXT NOT NULL, poster TEXT NOT NULL, acting TEXT NOT NULL, voice TEXT NOT NULL, season TEXT NOT NULL, episode TEXT NOT NULL, startedAt REAL, endedAt REAL NOT NULL, position REAL NOT NULL, duration REAL NOT NULL, finished INTEGER NOT NULL, source TEXT NOT NULL, isDeleted INTEGER NOT NULL) STRICT;
        CREATE TABLE select_positions (id TEXT NOT NULL PRIMARY KEY, acting TEXT NOT NULL, season TEXT, episode TEXT, subtitles TEXT) STRICT;
        """ + AccountShelf.schema + AccountShelf.importSchema + AccountShelf.pastSchema + SyncJournal.schema, nil, nil, nil)
        signIn(account)
    }

    @discardableResult
    func sql(_ sql: String, _ values: [String] = []) -> [String] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return ["error: " + String(cString: sqlite3_errmsg(db))] }
        defer { sqlite3_finalize(statement) }
        for (index, value) in values.enumerated() { sqlite3_bind_text(statement, Int32(index + 1), value, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self)) }
        var rows: [String] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: rows.append(sqlite3_column_text(statement, 0).map { String(cString: $0) } ?? "nil")
            case SQLITE_DONE: return rows
            default: return ["error: " + String(cString: sqlite3_errmsg(db))]
            }
        }
    }

    func run(_ step: SyncJournal.Step) {
        let answer = sql(step.sql, step.values)
        if !answer.isEmpty { expect(answer, [], "sync: \(step.sql.prefix(60))") }
    }

    func signIn(_ account: String) {
        for step in sql(AccountShelf.active).first.map({ AccountShelf.swap(from: $0, to: account) }) ?? AccountShelf.activate(account) { sql(step.sql, step.accounts) }
    }

    func watch(_ id: String, _ title: String, episode: String = "1", at end: Double, position: Double, finished: Bool = false, source: String = "player") {
        sql("""
        INSERT INTO viewings VALUES (?, ?, 'a.html', 'Имя «\(title)»', '', '56', 'Дубляж', '1', ?, NULL, \(end), \(position), 1400.0, \(finished ? 1 : 0), ?, 0)
        ON CONFLICT (id) DO UPDATE SET endedAt = excluded.endedAt, position = excluded.position, finished = excluded.finished
        """, [id, title, episode, source])
    }

    private var texts: [SyncJournal.Setting: String] {
        Dictionary(uniqueKeysWithValues: SyncJournal.Setting.allCases.map { setting in
            (setting, String(decoding: try! JSONSerialization.data(withJSONObject: settings[setting] ?? [:], options: .sortedKeys), as: UTF8.self))
        })
    }

    func look(_ now: Int64) { SyncJournal.look(settings: texts, now: now).forEach(run) }

    func file(_ part: String) -> String { "\(diskKey.name(of: sql(AccountShelf.active)[0]))-\(name)-\(part)" }

    /// As `HistorySync` does it.
    func sync(_ disk: SyncDisk, _ now: Int64) {
        look(now)
        var gathered: [String] = []
        for (name, data) in disk.files.sorted(by: { $0.key < $1.key }) where name.hasPrefix(diskKey.name(of: sql(AccountShelf.active)[0])) {
            let records = try! diskKey.open(data, name: name).records
            take(SyncJournal.news(records))
            if name == file("new") { gathered = records }
        }
        run(SyncJournal.met)
        let waiting = sql(SyncJournal.records(onlyWaiting: true))
        let isFirst = disk.files[file("all")] == nil
        guard !waiting.isEmpty || isFirst else { return }
        let changes = HistoryFiles.merged(gathered, adding: waiting)
        if isFirst || changes.count > HistoryFiles.few {
            let whole = sql(SyncJournal.records(onlyWaiting: false))
            guard !whole.isEmpty else { return }
            write(whole, "all", disk)
            write([], "new", disk)
        } else {
            write(changes, "new", disk)
        }
    }

    private func write(_ records: [String], _ part: String, _ disk: SyncDisk) {
        disk.files[file(part)] = try! diskKey.seal(HistoryFiles.Contents(device: name, name: name, records: records), name: file(part))
        run(SyncJournal.sent(records))
    }

    func take(_ news: SyncJournal.Step) {
        for record in sql(news.sql, news.values) {
            let one = try! JSONSerialization.jsonObject(with: Data(record.utf8)) as! [String: Any]
            let (kind, id) = (one["kind"] as! String, one["id"] as! String)
            if let step = SyncJournal.take(record, kind: kind) { run(step) }
            let setting = SyncJournal.Setting(rawValue: kind)
            if let setting { settings[setting, default: [:]][id] = one["data"] as? [String: Double] }
            run(SyncJournal.taken(record, kind: kind, settings: setting.map { texts[$0]! }))
        }
    }

    var history: [String] {
        sql("SELECT id || ' ' || titleId || ' ' || name || ' ' || endedAt || ' ' || position || ' ' || duration || ' ' || finished || ' ' || source || ' ' || isDeleted || ' ' || typeof(startedAt) || typeof(position) FROM viewings ORDER BY id")
    }
}

let (syncMac, syncTV, syncShared) = (SyncDevice("mac"), SyncDevice("tv"), SyncDisk())
syncMac.watch("a", "10", at: 1_700_000_000.5, position: 600.25)
syncMac.sql("INSERT INTO past_viewings VALUES ('p|1', '10', '', 'Имя', 'Name', '', 1, '1', '2', 'Серия', 1600000000.0, 0, 42.0, 'over')")
syncMac.sql("INSERT INTO select_positions VALUES ('10', '56', '1', '1', NULL)")
syncMac.settings[.edit] = ["10|1|1": ["madeAt": 1_700_000_100, "end": 1_690_000_000]]
syncMac.sync(syncShared, 1_700_000_200_000)
syncTV.sync(syncShared, 1_700_000_300_000)
expect(syncTV.history, syncMac.history, "sync: a viewing gets to the other device")
expect(syncTV.history.first, "a 10 Имя «10» 1700000000.5 600.25 1400.0 0 player 0 nullreal", "sync: as it was")
expect(syncTV.sql("SELECT caption || minutes || standing FROM past_viewings") + syncTV.sql("SELECT acting || typeof(subtitles) FROM select_positions"), ["Серия42.0over", "56null"], "sync: what's from a file, and the voice-over")
expect(syncTV.settings[.edit]?["10|1|1"], ["madeAt": 1_700_000_100, "end": 1_690_000_000], "sync: a date put right by hand")

// Nothing new: nothing goes, in either direction.
let syncBefore = syncShared.files
for device in [syncMac, syncTV, syncMac] { device.sync(syncShared, 1_700_000_400_000) }
expect(syncShared.files == syncBefore, true, "sync: what came isn't sent back")

// Gone on with on the TV, then again here.
syncTV.watch("a", "10", at: 1_700_001_000, position: 900)
syncTV.sync(syncShared, 1_700_001_000_000)
syncMac.sync(syncShared, 1_700_001_001_000)
expect(syncMac.sql("SELECT position FROM viewings"), ["900.0"], "sync: where it was left on the TV")

// Both with no connection: the later one stands on both, whoever is heard first.
syncMac.watch("a", "10", at: 1_700_002_000, position: 1000)
syncMac.look(1_700_002_000_000)
syncTV.watch("a", "10", at: 1_700_003_000, position: 1100)
syncTV.look(1_700_003_000_000)
syncTV.sync(syncShared, 1_700_004_000_000)
syncMac.sync(syncShared, 1_700_005_000_000)
syncTV.sync(syncShared, 1_700_006_000_000)
expect([syncMac, syncTV].map { $0.sql("SELECT position FROM viewings") }, [["1100.0"], ["1100.0"]], "sync: the later one stands")

// A clock that's behind: what's changed after the other's change was seen still comes after it.
syncMac.watch("a", "10", at: 1_700_003_500, position: 1200)
syncMac.sync(syncShared, 1_600_000_000_000)
syncTV.sync(syncShared, 1_700_007_000_000)
expect(syncTV.sql("SELECT position FROM viewings"), ["1200.0"], "sync: a clock that's behind")

// Changed while the file was on its way: it's neither lost nor taken for sent.
syncTV.watch("b", "20", at: 1_700_008_000, position: 100)
syncTV.look(1_700_008_000_000)
let syncOnItsWay = syncTV.sql(SyncJournal.records(onlyWaiting: true))
syncTV.watch("b", "20", at: 1_700_008_015, position: 115)
syncTV.look(1_700_008_015_000)
syncTV.run(SyncJournal.sent(syncOnItsWay))
expect(syncTV.sql("SELECT position FROM viewings WHERE id = 'b'") + syncTV.sql(SyncJournal.waiting), ["115.0", "1"], "sync: changed while the file was on its way")
syncTV.sync(syncShared, 1_700_008_016_000)
syncMac.sync(syncShared, 1_700_008_017_000)
expect(syncMac.sql("SELECT position FROM viewings WHERE id = 'b'"), ["115.0"], "sync: and it gets there next time")

// A tick taken off, and a date by hand taken back.
syncMac.sql("UPDATE viewings SET isDeleted = 1 WHERE id = 'b'")
syncMac.settings[.edit] = [:]
syncMac.sync(syncShared, 1_700_009_000_000)
syncTV.sync(syncShared, 1_700_009_001_000)
expect(syncTV.sql("SELECT isDeleted FROM viewings WHERE id = 'b'"), ["1"], "sync: a mark taken off")
expect(syncTV.settings[.edit], [:], "sync: a date taken back")

// A lost database doesn't take the history of the others with it, and gets its own back.
let syncNew = SyncDevice("mac")
syncNew.sync(syncShared, 1_700_010_000_000)
syncTV.sync(syncShared, 1_700_010_001_000)
expect([syncNew.history, syncTV.history], [syncMac.history, syncMac.history], "sync: after a lost database")
expect(syncTV.sql("SELECT COUNT(*) FROM viewings"), ["2"], "sync: nothing is lost with it")

// The folder emptied: the devices fill it again.
let syncSecond = SyncDisk()
for device in [syncMac, syncTV, syncMac] { device.sync(syncSecond, 1_700_011_000_000) }
let syncThird = SyncDevice("ipad")
syncThird.sync(syncSecond, 1_700_011_001_000)
expect(syncThird.history, syncMac.history, "sync: an emptied folder has all of it again")

// Another account's history stays its own.
syncMac.signIn("8")
syncMac.watch("c", "30", at: 1_700_012_000, position: 50)
syncMac.sync(syncSecond, 1_700_012_000_000)
syncTV.sync(syncSecond, 1_700_012_001_000)
expect(syncTV.sql("SELECT id FROM viewings ORDER BY id"), ["a", "b"], "sync: accounts don't mix")
syncMac.signIn("7")
let syncBack = syncSecond.files
syncMac.sync(syncSecond, 1_700_012_002_000)
expect(syncSecond.files == syncBack, true, "sync: back in the account, nothing to send")

// A thousand.
let (syncFull, syncEmpty, syncBig) = (SyncDevice("full"), SyncDevice("empty"), SyncDisk())
for n in 0 ..< 1000 { syncFull.watch("v\(n)", "\(n % 40)", episode: "\(n)", at: 1_700_000_000 + Double(n), position: 1, finished: true) }
syncFull.sync(syncBig, 1_700_020_000_000)
syncEmpty.sync(syncBig, 1_700_020_000_000)
expect(syncEmpty.history == syncFull.history && syncEmpty.history.count == 1000, true, "sync: a thousand")

// What another version may send and this one doesn't know would keep the history from opening.
let syncStrange = #"{"kind":"viewing","id":"z","stamp":5,"device":"x","data":{"titleId":"1","path":"","name":"","poster":"","acting":"","voice":"","season":"","episode":"","endedAt":1,"position":1,"duration":1,"finished":0,"source":"hologram","isDeleted":0}}"#
expect(SyncJournal.take(syncStrange, kind: "viewing").map { syncTV.sql($0.sql, $0.values) }, [], "sync: a source this version doesn't know")
expect(syncTV.sql("SELECT id FROM viewings ORDER BY id"), ["a", "b"], "sync: isn't taken")
expect(SyncJournal.take(syncStrange, kind: "hologram") == nil, true, "sync: nor a kind")

let (diskMac, diskTV, syncDisk) = (SyncDevice("mac"), SyncDevice("tv"), SyncDisk())
diskTV.sync(syncDisk, 1_700_000_000_000)
expect(syncDisk.files.count, 0, "disk: nothing watched, no files")
diskMac.watch("a", "10", at: 1_700_000_000.5, position: 600.25)
diskMac.settings[.edit] = ["10|1|1": ["madeAt": 1_700_000_100, "end": 1_690_000_000]]
diskMac.sync(syncDisk, 1_700_000_200_000)
diskTV.sync(syncDisk, 1_700_000_300_000)
expect(diskTV.history, diskMac.history, "disk: a viewing gets to the other device")
expect(diskTV.settings, diskMac.settings, "disk: and a date put right by hand")
let diskBefore = syncDisk.files
for device in [diskMac, diskTV, diskMac] { device.sync(syncDisk, 1_700_000_400_000) }
expect(syncDisk.files == diskBefore, true, "disk: nothing new, nothing written")

// Changed at the same moment on both: the same one stands on both, whoever writes first.
for (device, position) in [(diskMac, 700.0), (diskTV, 800.0)] {
    device.watch("a", "10", at: 1_700_001_000, position: position)
    device.look(1_700_001_000_000)
}
for device in [diskMac, diskTV, diskMac, diskTV] { device.sync(syncDisk, 1_700_001_001_000) }
expect([diskMac, diskTV].map { $0.sql("SELECT position FROM viewings") }, [["800.0"], ["800.0"]], "disk: two at the same moment")

// A date by hand taken back, and nothing at all is less than anything made at the same moment.
diskMac.settings[.edit] = [:]
for device in [diskMac, diskTV] { device.sync(syncDisk, 1_700_002_000_000) }
expect(diskTV.settings[.edit], [:], "disk: a date taken back")
let diskNothing = SyncJournal.news(diskTV.sql(SyncJournal.records(onlyWaiting: false)).map { $0.replacingOccurrences(of: #""data":\{.*\}\}$"#, with: #""data":null}"#, options: .regularExpression) })
expect(diskTV.sql(diskNothing.sql, diskNothing.values), [], "disk: nothing gives way to anything")

// A voice-over chosen for the first time on both, with no connection: the later one stands.
for (device, acting, now) in [(diskTV, "56", 1_700_002_100_000), (diskMac, "11", 1_700_002_200_000)] as [(SyncDevice, String, Int64)] {
    device.sql("INSERT INTO select_positions VALUES ('10', ?, '1', '1', NULL)", [acting])
    device.look(now)
}
for device in [diskMac, diskTV, diskMac] { device.sync(syncDisk, 1_700_002_300_000) }
expect([diskMac, diskTV].map { $0.sql("SELECT acting FROM select_positions") }, [["11"], ["11"]], "disk: the later first choice")
// One from before the disk gives way to any other.
let diskOld = SyncDevice("old")
diskOld.sql("INSERT INTO select_positions VALUES ('10', '99', '1', '1', NULL)")
diskOld.sync(syncDisk, 1_700_002_400_000)
expect(diskOld.sql("SELECT acting FROM select_positions"), ["11"], "disk: a choice from before the first exchange")

// Reminders and titles moved to another list by hand: set, taken back, set again.
let (handMac, handTV, handDisk) = (SyncDevice("mac"), SyncDevice("tv"), SyncDisk())
handMac.settings = [.reminder: ["5": ["released": 1]], .moved: ["6": ["at": 1_700_000_000]]]
handMac.sync(handDisk, 1_700_000_100_000)
handTV.sync(handDisk, 1_700_000_200_000)
expect(handTV.settings, handMac.settings, "by hand: a reminder and a moved title get to the other device")
let handBefore = handDisk.files
for device in [handMac, handTV, handMac] { device.sync(handDisk, 1_700_000_250_000) }
expect(handDisk.files == handBefore, true, "by hand: what came isn't sent back")
handTV.settings = [:]
handTV.sync(handDisk, 1_700_000_300_000)
handMac.sync(handDisk, 1_700_000_400_000)
expect(handMac.settings, [.reminder: [:], .moved: [:]], "by hand: both taken back")
handMac.settings[.reminder] = ["5": ["released": 2]]
handMac.sync(handDisk, 1_700_000_500_000)
handTV.sync(handDisk, 1_700_000_600_000)
expect(handTV.settings[.reminder], ["5": ["released": 2]], "by hand: asked for again")
// Set for the first time on both, with no connection: the later one stands.
for (device, released, now) in [(handTV, 3, 1_700_000_700_000), (handMac, 4, 1_700_000_800_000)] as [(SyncDevice, Double, Int64)] {
    device.settings[.reminder]?["7"] = ["released": released]
    device.look(now)
}
for device in [handMac, handTV, handMac] { device.sync(handDisk, 1_700_000_900_000) }
expect([handMac, handTV].map { $0.settings[.reminder]?["7"] }, [["released": 4], ["released": 4]], "by hand: the later of two")
// Taken off here; a device new to the exchange still has it from before.
handMac.settings[.reminder] = [:]
handMac.sync(handDisk, 1_700_001_000_000)
let handOld = SyncDevice("old")
handOld.settings[.reminder] = ["5": ["released": 1]]
handOld.sync(handDisk, 1_700_001_100_000)
expect(handOld.settings[.reminder], [:], "by hand: one from before the first exchange")

// More than a few changes: the whole is written again, and the changes start anew.
for n in 0 ..< 200 { diskMac.watch("m\(n)", "\(n)", at: 1_700_003_000 + Double(n), position: 1) }
diskMac.sync(syncDisk, 1_700_004_000_000)
expect(try! diskKey.open(syncDisk.files[diskMac.file("new")]!, name: diskMac.file("new")).records.count > 200, true, "disk: changes gather")
for n in 200 ..< 400 { diskMac.watch("m\(n)", "\(n)", at: 1_700_003_000 + Double(n), position: 1) }
diskMac.sync(syncDisk, 1_700_005_000_000)
expect(try! diskKey.open(syncDisk.files[diskMac.file("new")]!, name: diskMac.file("new")).records, [], "disk: then go into the whole")
diskTV.sync(syncDisk, 1_700_006_000_000)
expect(diskTV.history == diskMac.history && diskTV.history.count == 401, true, "disk: all of it gets there")

// A lost database takes its history back from its own files.
diskMac.watch("z", "99", at: 1_700_007_000, position: 5)
diskMac.sync(syncDisk, 1_700_007_000_000)
let diskAgain = SyncDevice("mac")
diskAgain.sync(syncDisk, 1_700_008_000_000)
expect(diskAgain.history, diskMac.history, "disk: after a lost database")

// The files' format, the same as on Apple TV: made there, from made-up data.
let diskSample = Data(base64Encoded: "AAECAwQFBgcICQoLr+WFdfNGz9gqL+OjiY69BUpGw0NkKgFOXhByqBhVMJ7npr1esAOtLc/Fhotiyp827l24gA4SZ3u4RycMMVj8yP9CNk6WUoe6z/i/5XcNKZZR3Aajnv0CTNnQCrVxq8mIrXgUWdZ93hXpgUS6/jRAnum6ClJz91+POB0=")!
let diskSampleName = HistoryFiles.new(diskKey.name(of: "7"), "tv")
let diskContents = HistoryFiles.Contents(device: "tv", name: "Гостиная", records: [#"{"kind":"forgotten","id":"10","stamp":5,"data":{"at":1.5}}"#])
expect(diskSampleName, "8cf321474cdc9a43-tv-new", "disk: a file's name")
expect(try? diskKey.open(diskSample, name: diskSampleName), diskContents, "disk: a file from Apple TV")
expect(try? diskKey.open(diskKey.seal(diskContents, name: "a"), name: "a"), diskContents, "disk: one of its own")
expect(try? diskKey.open(diskSample, name: "other"), nil, "disk: a file by another name")
expect(try? HistoryFiles.Key("0123-4567-89AB-CDEG")!.open(diskSample, name: diskSampleName), nil, "disk: another key")
expect([diskKey.shown, HistoryFiles.Key(" o123 4567-89ab-cdef")?.shown], ["0123-4567-89AB-CDEF", "0123-4567-89AB-CDEF"], "disk: the key as it's typed")
expect(["0123", "0123-4567-89AB-CDEU", ""].map { HistoryFiles.Key($0) == nil }, [true, true, true], "disk: not a key")
expect(HistoryFiles.Key(HistoryFiles.Key().shown) != nil, true, "disk: a key made here")
expect(["8cf321474cdc9a43-0123456789abcdef0123456789abcdef-all", "8cf321474cdc9a43-tv-new", "photo.jpg"].map(HistoryFiles.isOne), [true, false, false], "disk: which files are the history's")
expect(HistoryFiles.merged([#"{"kind":"a","id":"1","stamp":5}"#, #"{"kind":"a","id":"2","stamp":5}"#], adding: [#"{"kind":"a","id":"1","stamp":6}"#, #"{"kind":"a","id":"2","stamp":4}"#]),
       [#"{"kind":"a","id":"1","stamp":6}"#, #"{"kind":"a","id":"2","stamp":5}"#], "disk: the later change of each")

// The voice-overs' seasons, as their window says them.
func voiceSeasons(_ names: [String], daysAgo: Double = 0) -> VoiceSeasons {
    VoiceSeasons(seasons: names.map { .init(id: $0, name: $0) }, readAt: Date(timeIntervalSince1970: 1_800_000_000 - daysAgo * 86400))
}
let voicesNow = Date(timeIntervalSince1970: 1_800_000_000)
expect(voiceSeasons((1 ... 12).map(String.init)).text, "сезоны 1–12", "voices: a run of seasons")
expect(voiceSeasons((Array(1 ... 17) + [20, 21]).map(String.init)).text, "сезоны 1–17, 20–21", "voices: a gap")
expect(voiceSeasons(["3"]).text, "сезон 3", "voices: one season")
expect(voiceSeasons(["10", "2", "1", "1"]).text, "сезоны 1–2, 10", "voices: out of order")
expect(voiceSeasons(["1", "2", "Спецвыпуски"]).text, "сезоны 1–2, Спецвыпуски", "voices: one with a name")
expect(voiceSeasons(["Спецвыпуски"]).text, "Спецвыпуски", "voices: only one with a name")
expect(voiceSeasons([]).text, nil, "voices: none")
expect(voiceSeasons(["21", "22"]).has("1"), false, "voices: no such season")
let voicesKnown = ["56": voiceSeasons(["1"], daysAgo: 6), "238": voiceSeasons(["1"], daysAgo: 8)]
expect(VoiceSeasons.unread(["56", "56", "238", "9", "9", "7"], known: voicesKnown, limit: 10, now: voicesNow), ["238", "9", "7"], "voices: asked about once, and again after a week")
expect(VoiceSeasons.unread(["1", "2", "3"], known: [:], limit: 2, now: voicesNow), ["1", "2"], "voices: no more than the limit")
expect(VoiceSeasons.trimmed(["a": ["1": voiceSeasons([], daysAgo: 3)], "b": ["1": voiceSeasons([], daysAgo: 1)], "c": ["1": voiceSeasons([], daysAgo: 2)]], limit: 2).keys.sorted(), ["b", "c"], "voices: the oldest title goes")

// Requests to the site leave a gap apart, and nobody waits once the line is empty.
var paceLine = PaceLine()
expect((0 ..< 3).map { _ in paceLine.wait(gap: 0.5, now: 10) }, [0, 0.5, 1], "pace: a burst is spread out")
expect(paceLine.wait(gap: 0.5, now: 20), 0, "pace: at once after a while")
var quietLine = PaceLine()
expect([quietLine.wait(gap: 2, now: 10, isAfterNow: true), quietLine.wait(gap: 3, now: 10, isAfterNow: true)], [2, 5], "pace: in the background, a gap before the first too")
expect(Relaunch.isRecent(today.addingTimeInterval(-60), for: Relaunch.shelf, now: today), true, "relaunch: a minute ago")
expect(Relaunch.isRecent(today.addingTimeInterval(-3600), for: Relaunch.shelf, now: today), false, "relaunch: an hour ago")
expect(Relaunch.isRecent(today.addingTimeInterval(60), for: Relaunch.shelf, now: today), false, "relaunch: the clock was set back")
expect(Relaunch.isRecent(nil, for: Relaunch.shelf, now: today), false, "relaunch: never")

// «Что нового»: once after the update, whichever version it came with.
let news = WhatsNew(version: "1.9.0", title: "", summary: "", symbol: "", tags: [], points: [], fixes: [])
expect(news.isDue(seen: nil, appVersion: "1.9.0"), true, "what's new: updated to it")
expect(news.isDue(seen: "1.8.0", appVersion: "1.10.0"), true, "what's new: updated past it")
expect(news.isDue(seen: "1.9.0", appVersion: "1.9.1"), false, "what's new: shown already")
expect(news.isDue(seen: nil, appVersion: "1.8.2"), false, "what's new: not out yet")

print(failures == 0 ? "✓ \(checks) checks passed" : "\(failures) of \(checks) checks failed")
exit(failures == 0 ? 0 : 1)
