// Checks the site's page parsers (VideoLib/Data/Parsing) on their own: `scripts/tests/run.sh`.
//
// The pages here are made up from what the parsers look for: invented names, the placeholder address. They catch a
// change in the app's code or in SwiftSoup, not a change on the site itself.

import Defaults
import Foundation
import SwiftSoup

/// The app's own keys are in Core/Defaults.swift, which brings the player and the network along.
extension Defaults.Keys {
    static let mirror = Key<URL>("mirror", default: URL(string: "https://example.invalid/")!)
    static let isUserPremium = Key<Int?>("is_user_premium", default: nil)
}

@main
@MainActor
enum ParsingTests {
    static var failures = 0
    static var checks = 0

    static func main() {
        run("title cards", titleCards)
        run("page checks", pageChecks)
        run("film page", filmPage)
        run("series page", seriesPage)
        run("title without a player", unavailablePage)
        run("bookmarks on a title's page", titleBookmarks)
        run("seasons", seasons)
        run("video", video)
        run("encrypted video", encryptedVideo)
        run("trailer", trailer)
        run("comments", comments)
        run("likes", likes)
        run("quick info", quickInfo)
        run("person", person)
        run("collections", collections)
        run("categories", categories)
        run("continue watching", watchingLater)
        run("series updates", seriesUpdates)
        run("account", account)
        run("thumbnails", thumbnails)

        Defaults.reset(.isUserPremium)
        print(failures == 0 ? "✓ \(checks) checks passed" : "\(failures) of \(checks) checks failed")
        exit(failures == 0 ? 0 : 1)
    }

    // MARK: - Checking

    static func expect<T: Equatable>(_ got: T, _ want: T, _ what: String, line: Int = #line) {
        checks += 1
        if got != want {
            failures += 1
            print("✗ \(what) (line \(line)): got \(got), want \(want)")
        }
    }

    /// An unexpected error fails its own group only; the rest still run.
    static func run(_ name: String, _ body: @MainActor () throws -> Void) {
        do {
            try body()
        } catch {
            checks += 1
            failures += 1
            print("✗ \(name): threw \(String(reflecting: error))")
        }
    }

    static func expectError(_ what: String, line: Int = #line, _ body: @MainActor () throws -> Void, is matches: @MainActor (VideoLibError) -> Bool) {
        checks += 1
        do {
            try body()
            failures += 1
            print("✗ \(what) (line \(line)): no error")
        } catch let error as VideoLibError where matches(error) {
            return
        } catch {
            failures += 1
            print("✗ \(what) (line \(line)): threw \(String(reflecting: error))")
        }
    }

    static func isNull(_ error: VideoLibError) -> Bool {
        if case .null = error { true } else { false }
    }

    static func isLoginRequired(_ error: VideoLibError) -> Bool {
        if case .loginRequired = error { true } else { false }
    }

    static func isParseJson(_ error: VideoLibError) -> Bool {
        if case .parseJson = error { true } else { false }
    }

    // MARK: - Pieces of pages

    static func page(_ body: String) -> String {
        "<!DOCTYPE html><html><head><title>Образец</title></head><body><div id=\"wrapper\">\(body)</div></body></html>"
    }

    static func json(_ object: [String: Any]) throws -> String {
        try String(decoding: JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    static func card(_ path: String = "films/drama/101-obrazec-2020.html", name: String = "Образец", cat: String = "films", rating: String = "", info: String = "") -> String {
        """
        <div class="b-content__inline_item" data-id="101" data-url="https://example.invalid/\(path)">
          <div class="b-content__inline_item-cover">
            <a href="https://example.invalid/\(path)">
              <img src="https://example.invalid/i/101.jpg" alt="">
              <span class="cat \(cat)"><i class="entity">Вид</i>\(rating)</span>
              \(info)
            </a>
          </div>
          <div class="b-content__inline_item-link">
            <a href="https://example.invalid/\(path)">\(name)</a>
            <div>2020, Страна, Драмы</div>
          </div>
        </div>
        """
    }

    static let signIn = "<form id=\"check-form\" action=\"/ajax/login/\"><input name=\"login_name\"></form>"

    // MARK: - Lists

    static func titleCards() throws {
        let (title, movies) = try MovieListsParser.parse(from: page("""
        <div class="b-content__htitle"><h1>Фильмы</h1></div>
        \(card(rating: "<i class=\"b-category-bestrating\">(8.1)</i>"))
        \(card("series/comedy/102-vtoroy.html", name: "Второй", cat: "series", info: "<span class=\"info\">2 сезон, 5 серия</span>"))
        \(card("series/comedy/103-tretiy.html", cat: "series", info: "<span class=\"info\">3 сезон<br>12 серия</span>"))
        \(card("series/comedy/104-chetvertyy.html", cat: "series", info: "<span class=\"info\">Завершен (2 сезона, 20 серий)</span>"))
        \(card("animation/fantasy/105-pyatyy.html", cat: "animation", info: "<span class=\"info\">В ожидании</span>"))
        \(card("cartoons/family/106-shestoy.html", cat: "cartoons"))
        \(card("show/music/107-sedmoy.html", cat: "show"))
        \(card("other/other/108-vosmoy.html", cat: "nechto"))
        """))

        expect(title, "Фильмы", "list: heading")
        expect(movies.count, 8, "list: every card")
        guard movies.count == 8 else { return }
        expect(movies[0].movieId, "films/drama/101-obrazec-2020.html", "card: id is the path, no address")
        expect(movies[0].name, "Образец", "card: name")
        expect(movies[0].details, "2020, Страна, Драмы", "card: details")
        expect(movies[0].poster, "https://example.invalid/i/101.jpg", "card: poster")
        expect(movies[0].cat, .film(8.1), "card: film with a rating")
        expect(movies[0].info, nil, "card: no info")
        expect(movies[1].cat, .series(nil), "card: series without a rating")
        expect(movies[1].info, .series(2, 5), "card: season and episode by a comma")
        expect(movies[2].info, .series(3, 12), "card: season and episode on two lines")
        expect(movies[3].info, .completed, "card: completed")
        expect(movies[4].cat, .anime(nil), "card: anime")
        expect(movies[4].info, .wait, "card: awaited")
        expect(movies[5].cat, .cartoon(nil), "card: cartoon")
        expect(movies[6].cat, .show(nil), "card: show")
        expect(movies[7].cat, nil, "card: a kind the app doesn't know")

        expect(try SearchParser.parseSearch(from: page(card())).map(\.name), ["Образец"], "search: results")
        expect(try SearchParser.parseSearch(from: page("<p>Ничего не найдено</p>")).count, 0, "search: nothing found")
        expect(try CollectionsParser.parseMoviesInCollection(from: page(card())).map(\.name), ["Образец"], "collection: titles")
        expect(try MovieListsParser.parseHotMovies(from: card()).map(\.name), ["Образец"], "hot: a fragment, no #wrapper")

        expectError("card: no address", { _ = try MovieListsParser.parse(from: page(card().replacingOccurrences(of: "data-url", with: "data-other"))) }, is: isNull)
    }

    static func pageChecks() throws {
        expectError("the sign-in page", { _ = try MovieListsParser.parse(from: page(signIn)) }, is: isLoginRequired)
        expectError("the sign-in form in a fragment", { _ = try MovieListsParser.parseHotMovies(from: signIn) }, is: isLoginRequired)
        expectError("not the site's page", { _ = try MovieListsParser.parse(from: "<html><body>Адрес закрыт</body></html>") }, is: {
            if case .mirrorBanned = $0 { true } else { false }
        })

        _ = try MovieListsParser.parse(from: page("<div class=\"b-tophead-premuser\">Осталось <b>30 дней</b></div>"))
        expect(Defaults[.isUserPremium], 30, "premium: days left")
        _ = try MovieListsParser.parse(from: page(""))
        expect(Defaults[.isUserPremium], nil, "premium: none")
    }

    // MARK: - A title's page

    static let filmRows = """
    <tr><td class="l"><h2>Рейтинги</h2>:</td><td>
      <span class="b-post__info_rates imdb"><a href="/help/\("https%3A%2F%2Fexample.invalid%2Ftitle%2F1%2F".base64Encoded)/">IMDb</a>: <span class="bold">7.5</span> <i>(1 234 567)</i></span>
      <span class="b-post__info_rates kp"><a href="/help/\("https%3A%2F%2Fexample.invalid%2Ffilm%2F2%2F".base64Encoded)/">Кинопоиск</a>: <span class="bold">6.9</span> <i>(850)</i></span>
    </td></tr>
    <tr><td class="l"><h2>Входит в списки</h2>:</td><td><a href="https://example.invalid/films/best/drama/">Лучшие драмы</a> (12 место)<br><a href="https://example.invalid/films/best/2020/">Лучшие фильмы 2020</a> (3 место)</td></tr>
    <tr><td class="l"><h2>Слоган</h2>:</td><td>«Просто образец»</td></tr>
    <tr><td class="l"><h2>Дата выхода</h2>:</td><td>5 мая <a href="https://example.invalid/year/2020/">2020 года</a></td></tr>
    <tr><td class="l"><h2>Страна</h2>:</td><td><a href="https://example.invalid/country/Strana/">Страна</a>, <a href="https://example.invalid/country/Drugaya/">Другая</a></td></tr>
    <tr><td class="l"><h2>Режиссер</h2>:</td><td><div class="persons-list-holder"><span class="item"><span class="person-name-item" data-photo="https://example.invalid/i/p7.jpg"><a href="https://example.invalid/person/7-ivan-obrazcov/"><span itemprop="name">Иван Образцов</span></a></span></span></div></td></tr>
    <tr><td class="l"><h2>Жанр</h2>:</td><td><a href="https://example.invalid/films/drama/">Драмы</a>, <a href="https://example.invalid/films/thriller/">Триллеры</a></td></tr>
    <tr><td class="l"><h2>В переводе</h2>:</td><td>Дубляж</td></tr>
    <tr><td class="l"><h2>Возраст</h2>:</td><td><span class="bold">16+</span> только для взрослых</td></tr>
    <tr><td class="l"><h2>Время</h2>:</td><td>118 мин.</td></tr>
    <tr><td class="l"><h2>Из серии</h2>:</td><td><a href="https://example.invalid/collections/9-pro-obrazcy/">Про образцы</a></td></tr>
    <tr><td colspan="2"><div class="persons-list-holder"><span class="l inline">В ролях актеры</span>: <span class="item"><span class="person-name-item" data-photo="null"><a href="https://example.invalid/person/8-anna-primerova/">Анна Примерова</a></span></span>, <span class="item">и другие</span></div></td></tr>
    """

    static func titlePage(rows: String, rating: String = "", player: String = "", extra: String = "") -> String {
        page("""
        <input type="hidden" id="ctrl_favs" value="kod-izbrannogo">
        <div class="b-content__main">
          <div class="b-post__title"><h1>Образец</h1></div>
          <div class="b-post__origtitle">Sample</div>
          <div class="b-sidecover"><a href="https://example.invalid/i/big.jpg"><img src="https://example.invalid/i/small.jpg"></a></div>
          <div class="b-post__rating">\(rating)</div>
          <table class="b-post__info">\(rows)</table>
          <div class="b-post__description"><div class="b-post__description_title">Про что</div><div class="b-post__description_text">Описание образца.</div></div>
          \(player)
        </div>
        \(extra)
        """)
    }

    static func filmPage() throws {
        let movie = try MovieDetailsParser.parseMovieDetails(from: titlePage(
            rows: filmRows,
            rating: "<span class=\"num\">8.25</span> <span class=\"votes\">(<span>12 345</span>)</span><div class=\"b-post__rating_wrapper\"></div>",
            player: """
            <div class="b-player"><div class="b-player__container_cdn" id="cdnplayer-container"></div></div>
            <script>$(function () { site.initCDNMoviesEvents(101, 56, 0, 0, 0, 'example.invalid', false, {"id":"cdnplayer"}); });</script>
            """,
            extra: """
            <button id="comments-list-button">Комментарии <em>42</em></button>
            <div class="b-post__partcontent">
              <div class="b-post__partcontent_item" data-url="https://example.invalid/films/drama/201-obrazec-2.html"><div class="td num">2</div><div class="td title">Образец 2</div><div class="td year">2022 год</div><div class="td rating">7.1</div></div>
              <div class="b-post__partcontent_item current"><div class="td num">1</div><div class="td title">Образец</div><div class="td year">2020 год</div><div class="td rating">—</div></div>
            </div>
            <div class="b-sidelist__holder">\(card("films/drama/301-pohozhiy.html", name: "Похожий"))</div>
            """
        ), movieId: "films/drama/101-obrazec-2020.html")

        expect(movie.movieId, "films/drama/101-obrazec-2020.html", "film: id")
        expect(movie.nameRussian, "Образец", "film: name")
        expect(movie.nameOriginal, "Sample", "film: original name")
        expect(movie.hposter, "https://example.invalid/i/big.jpg", "film: large poster")
        expect(movie.poster, "https://example.invalid/i/small.jpg", "film: poster")
        expect(movie.description, "Описание образца.", "film: description")
        expect(movie.favs, "kod-izbrannogo", "film: the bookmarks' code")
        expect(movie.rated, false, "film: not rated yet")
        expect(movie.rating, 8.25, "film: rating")
        expect(movie.votes, "12.3K", "film: votes, shortened")

        expect(movie.imdbRating?.value, 7.5, "film: IMDb")
        expect(movie.imdbRating?.votesCount, "1.2M", "film: IMDb votes")
        expect(movie.imdbRating?.link, "https://example.invalid/title/1/", "film: IMDb link out of base64")
        expect(movie.kpRating?.value, 6.9, "film: Kinopoisk")
        expect(movie.kpRating?.votesCount, "850", "film: Kinopoisk votes")
        expect(movie.waRating, nil, "film: no third rating")

        expect(movie.lists?.map(\.name), ["Лучшие драмы", "Лучшие фильмы 2020"], "film: lists")
        expect(movie.lists?.map(\.listId), ["films/best/drama/", "films/best/2020/"], "film: lists' ids")
        expect(movie.lists?.map(\.moviePosition), [12, 3], "film: places in the lists")
        expect(movie.slogan, "«Просто образец»", "film: slogan")
        expect(movie.releaseDate, "5 мая 2020 года", "film: release date")
        expect(movie.year, nil, "film: no year of its own")
        expect(movie.countries?.map(\.name), ["Страна", "Другая"], "film: countries")
        expect(movie.countries?.first?.countryId, "country/Strana/", "film: country's id")
        expect(movie.genres?.map(\.name), ["Драмы", "Триллеры"], "film: genres")
        expect(movie.genres?.map(\.genreId), ["films/drama/", "films/thriller/"], "film: genres' ids")
        expect(movie.ageRestriction, "16+", "film: age")
        expect(movie.duration, 118, "film: minutes")
        expect(movie.collections?.map(\.collectionId), ["9-pro-obrazcy/"], "film: collection's id")
        expect(movie.collections?.map(\.name), ["Про образцы"], "film: collection")
        expect(movie.producer?.map(\.name), ["Иван Образцов"], "film: director")
        expect(movie.producer?.first?.personId, "person/7-ivan-obrazcov/", "film: director's id")
        expect(movie.producer?.first?.photo, "https://example.invalid/i/p7.jpg", "film: director's photo")
        expect(movie.actors?.map(\.name), ["Анна Примерова"], "film: cast, without «и другие»")
        expect(movie.actors?.first?.photo, "", "film: no photo")

        expect(movie.available, true, "film: can be watched")
        expect(movie.comingSoon, false, "film: is out")
        expect(movie.voiceActing?.map(\.name), ["Дубляж"], "film: the only voice acting, from the table")
        expect(movie.voiceActing?.first?.translatorId, "56", "film: its id, from the player's script")
        expect(movie.voiceActing?.first?.voiceId, "101", "film: the title's number")
        expect(movie.voiceActing?.first?.isSelected, true, "film: chosen")
        expect(movie.series, nil, "film: no episodes")
        expect(movie.schedule, nil, "film: no schedule")
        expect(movie.voiceActingRating?.count, nil, "film: no voice acting rating")

        expect(movie.franchise?.map(\.name), ["Образец 2", "Образец"], "film: franchise")
        expect(movie.franchise?.map(\.position), [2, 1], "film: franchise order")
        expect(movie.franchise?.map(\.year), ["2022", "2020"], "film: franchise years")
        expect(movie.franchise?.map(\.rating), [7.1, nil], "film: franchise ratings")
        expect(movie.franchise?.map(\.current), [false, true], "film: this part")
        expect(movie.franchise?.map(\.franchiseId), ["films/drama/201-obrazec-2.html", nil], "film: franchise ids")
        expect(movie.watchAlsoMovies.map(\.name), ["Похожий"], "film: watch also")
        expect(movie.commentsCount, 42, "film: comments")
    }

    static let seasonTabs = """
    <ul id="simple-seasons-tabs">
      <li class="b-simple_season__item" data-tab_id="1">Сезон 1</li>
      <li class="b-simple_season__item active" data-tab_id="2">Сезон 2</li>
    </ul>
    <div id="simple-episodes-tabs">
      <ul id="simple-episodes-list-1">
        <li class="b-simple_episode__item" data-season_id="1" data-episode_id="1">Серия 1</li>
      </ul>
      <ul id="simple-episodes-list-2">
        <li class="b-simple_episode__item" data-season_id="2" data-episode_id="1">Серия 1</li>
        <li class="b-simple_episode__item active" data-season_id="2" data-episode_id="2">Серия 2</li>
      </ul>
    </div>
    """

    static func seriesPage() throws {
        let popup = [("Дубляж", "60,5%", ""), ("Другая студия", "39,5%", "<img src='https://example.invalid/i/flags/ua.png'>")]
            .map { "<div class='inner'><div class='title'>\($0.0)\($0.2)</div><div class='count'>\($0.1)</div></div>" }
            .joined()
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")

        let movie = try MovieDetailsParser.parseMovieDetails(from: titlePage(
            rows: "<tr><td class=\"l\"><h2>Год</h2>:</td><td>2021</td></tr>",
            player: """
            <span class="b-rgstats__help" title="\(popup)"></span>
            <ul id="translators-list">
              <li class="b-translator__item active" data-translator_id="56" data-camrip="0" data-ads="1" data-director="0">Дубляж</li>
              <li class="b-translator__item b-prem_translator" data-translator_id="238" data-camrip="0" data-ads="0" data-director="1">Другая студия <img src="https://example.invalid/i/flags/ua.png"></li>
            </ul>
            <div class="b-player__container_cdn"></div>
            \(seasonTabs)
            """,
            extra: """
            <div class="b-post__schedule_block">
              <div class="b-post__schedule_block_title"><div class="title">Образец 2 сезон</div></div>
              <table>
                <tr><td class="td-1">2 сезон 3 серия</td><td class="td-2"><b>Третья</b><span>Third</span></td><td class="td-3"></td><td class="td-4">1 июня 2026</td></tr>
                <tr><td class="td-1">2 сезон 2 серия</td><td class="td-2"><b>Вторая</b></td><td class="td-3"></td><td class="td-4">25 мая 2026</td></tr>
                <tr><td colspan="4" class="load-more">Показать ещё</td></tr>
              </table>
            </div>
            """
        ), movieId: "series/comedy/102-vtoroy.html")

        expect(movie.year, "2021", "series: year")
        expect(movie.rated, true, "series: no stars to press, so rated")
        expect(movie.rating, nil, "series: no rating")
        expect(movie.voiceActing?.map(\.name), ["Дубляж", "Другая студия 🇺🇦"], "series: voice actings, with a flag")
        expect(movie.voiceActing?.map(\.translatorId), ["56", "238"], "series: their ids")
        expect(movie.voiceActing?.map(\.isSelected), [true, false], "series: the chosen one")
        expect(movie.voiceActing?.map(\.isPremium), [false, true], "series: the paid one")
        expect(movie.voiceActing?.map(\.isAds), ["1", "0"], "series: with ads")
        expect(movie.voiceActing?.map(\.isDirector), ["0", "1"], "series: director's cut")
        let twice = ["", "0", "1"].map {
            MovieVoiceActing(name: "Дубляж", voiceId: "102", translatorId: "56", isCamrip: "0", isAds: "0", isDirector: $0, isPremium: false, isSelected: false, url: nil).variant
        }
        expect(twice[0] == twice[1], true, "voice actings: no mark is the same as an empty one")
        expect(twice[1] == twice[2], false, "voice actings: the director's cut under the same number is another one")
        expect(movie.series.map { [$0.acting, $0.season, $0.episode] }, ["56", "2", "2"], "series: where the page is")
        expect(movie.series?.seasons?.isEmpty, false, "series: the page has its episodes")
        expect("series/drama/123-obrazec-2020.html".id, "123", "series: its number, by which the site is asked for episodes")
        expect("123".id, nil, "series: a number stays as it is")
        expect(movie.voiceActingRating?.map(\.name), ["Дубляж", "Другая студия 🇺🇦"], "series: rated voice actings")
        expect(movie.voiceActingRating?.map(\.percent), [60.5, 39.5], "series: their shares")
        expect(movie.schedule?.map(\.name), ["Образец 2 сезон"], "series: schedule")
        expect(movie.schedule?.first?.items.map(\.title), ["2 сезон 3 серия", "2 сезон 2 серия"], "series: schedule's episodes only")
        expect(movie.schedule?.first?.items.map(\.russianEpisodeName), ["Третья", "Вторая"], "series: episode names")
        expect(movie.schedule?.first?.items.map(\.originalEpisodeName), ["Third", nil], "series: original episode names")
        expect(movie.schedule?.first?.items.map(\.releaseDate), ["1 июня 2026", "25 мая 2026"], "series: dates")
    }

    static func unavailablePage() throws {
        let year = "<tr><td class=\"l\"><h2>Год</h2>:</td><td>2027</td></tr>"
        let blocked = try MovieDetailsParser.parseMovieDetails(from: titlePage(rows: year), movieId: "films/drama/101-obrazec-2020.html")
        expect(blocked.available, false, "no player: can't be watched")
        expect(blocked.voiceActing, nil, "no player: no voice actings")
        expect(blocked.commentsCount, 0, "no comments button: none")

        let soon = try MovieDetailsParser.parseMovieDetails(
            from: titlePage(rows: year, player: "<div class=\"b-post__status_logo\"></div><div class=\"b-player__container_cdn\"></div>"),
            movieId: "films/drama/101-obrazec-2020.html"
        )
        expect(soon.comingSoon, true, "awaited: said so")
        expect(soon.voiceActing, nil, "awaited: no voice actings")

        expectError("not a title's page", { _ = try MovieDetailsParser.parseMovieDetails(from: page("<p>404</p>"), movieId: "1") }, is: isNull)
    }

    static func titleBookmarks() throws {
        let bookmarks = try MovieDetailsParser.parseBookmarks(from: page("""
        <div id="user-favorites-list">
          <div class="hd-label-row"><input type="checkbox" value="11" checked="checked"><label>Посмотреть (потом) <small>(<b>3</b>)</small></label></div>
          <div class="hd-label-row"><input type="checkbox" value="12"><label>Любимое <small>(<b>0</b>)</small></label></div>
        </div>
        """))
        expect(bookmarks.map(\.bookmarkId), [11, 12], "bookmarks: ids")
        expect(bookmarks.map(\.name), ["Посмотреть (потом)", "Любимое"], "bookmarks: names without the count")
        expect(bookmarks.map(\.count), [3, 0], "bookmarks: counts")
        expect(bookmarks.map(\.isChecked), [true, false], "bookmarks: where the title is")
    }

    // MARK: - Seasons, video, trailer

    static func seasons() throws {
        func check(_ seasons: [MovieSeason], _ what: String) {
            expect(seasons.map(\.seasonId), ["1", "2"], "\(what): ids")
            expect(seasons.map(\.name), ["1", "2"], "\(what): numbers for names")
            expect(seasons.map(\.isSelected), [false, true], "\(what): the chosen season")
            expect(seasons.map { $0.episodes.map(\.episodeId) }, [["1"], ["1", "2"]], "\(what): episodes")
            expect(seasons.last?.episodes.map(\.isSelected), [false, true], "\(what): the chosen episode")
        }

        try check(MovieDetailsParser.parseSeriesSeasons(from: seasonTabs), "seasons on a page")
        try check(MovieDetailsParser.parseSeriesSeasons(from: json([
            "success": true,
            "seasons": "<li class=\"b-simple_season__item\" data-tab_id=\"1\">Сезон 1</li><li class=\"b-simple_season__item active\" data-tab_id=\"2\">Сезон 2</li>",
            "episodes": "<ul><li class=\"b-simple_episode__item\" data-season_id=\"1\" data-episode_id=\"1\">Серия 1</li></ul><ul><li class=\"b-simple_episode__item\" data-season_id=\"2\" data-episode_id=\"1\">Серия 1</li><li class=\"b-simple_episode__item active\" data-season_id=\"2\" data-episode_id=\"2\">Серия 2</li></ul>",
        ])), "seasons in an answer")

        let single = try MovieDetailsParser.parseSeriesSeasons(from: """
        <div id="simple-episodes-tabs"><ul id="simple-episodes-list-4">
          <li class="b-simple_episode__item active" data-season_id="4" data-episode_id="7">Серия 7</li>
          <li class="b-simple_episode__item" data-season_id="4" data-episode_id="8">Спецвыпуск</li>
        </ul></div>
        """)
        expect(single.map(\.name), ["4"], "one season without tabs: its number")
        expect(single.first?.isSelected, true, "one season without tabs: chosen")
        expect(single.first?.episodes.map(\.name), ["7", "Спецвыпуск"], "one season without tabs: episode names")

        expectError("seasons: an answer without them", { _ = try MovieDetailsParser.parseSeriesSeasons(from: "{\"success\":false}") }, is: isParseJson)
        expectError("seasons: refused with a word why", { _ = try MovieDetailsParser.parseSeriesSeasons(from: "{\"success\":false,\"message\":\"Ошибка\"}") }, is: isParseJson)
        expectError("seasons: a page without them", { _ = try MovieDetailsParser.parseSeriesSeasons(from: "<p>Пусто</p>") }, is: isParseJson)
    }

    static let streams = "[360p]https://example.invalid/v/360.mp4:hls:manifest.m3u8 or https://example.invalid/v/360.mp4,[720p]https://example.invalid/v/720.mp4:hls:manifest.m3u8 or https://reserve.example.invalid/v/720.mp4,[1080p]null,[<span>1080p Ultra</span> <img src=\"/i/premium.png\">]null"

    static func video() throws {
        let video = try MovieDetailsParser.parseMovieVideo(from: json([
            "success": true,
            "url": streams,
            "premium_content": 0,
            "subtitle": "[Русские]https://example.invalid/s/ru.vtt,[English]https://example.invalid/s/en.vtt,[Прочие]https://example.invalid/s/x.vtt",
            "subtitle_lns": ["off": "", "Русские": "ru", "English": "en"],
            "thumbnails": "/thumbs/101.vtt",
        ]))
        expect(video.videos.map(\.quality), ["360p", "720p", "1080p", "1080p Ultra"], "video: qualities")
        expect(video.videos.first?.urls.map(\.absoluteString), ["https://example.invalid/v/360.mp4"], "video: the same file once, no hls tail")
        expect(video.videos.dropFirst().first?.urls.map(\.absoluteString), ["https://example.invalid/v/720.mp4", "https://reserve.example.invalid/v/720.mp4"], "video: a second server")
        expect(video.getAvailableQualities(), ["360p", "720p"], "video: open qualities")
        expect(video.getAccountQualities(), ["1080p"], "video: for those signed in")
        expect(video.getLockedQualities(), ["1080p Ultra"], "video: for those who pay")
        expect(video.needPremium, false, "video: not a paid title")
        expect(video.subtitles.map(\.lang), ["ru", "en"], "video: subtitles with a known language")
        expect(video.subtitles.first?.link, "https://example.invalid/s/ru.vtt", "video: subtitles' link")
        expect(video.thumbnails, "/thumbs/101.vtt", "video: thumbnails")

        let onPage = try MovieDetailsParser.parseMovieVideo(from: page("""
        <script>$(function () { site.initCDNMoviesEvents(101, 56, 0, 0, 0, 'example.invalid', false, {"id":"cdnplayer","streams":"[480p]https:\\/\\/example.invalid\\/v\\/480.mp4","subtitle":false,"premium_content":1}); });</script>
        """))
        expect(onPage.videos.map(\.quality), ["480p"], "video on a page: quality")
        expect(onPage.videos.first?.urls.map(\.absoluteString), ["https://example.invalid/v/480.mp4"], "video on a page: link")
        expect(onPage.subtitles.count, 0, "video on a page: no subtitles")
        expect(onPage.needPremium, true, "video on a page: a paid title")

        expectError("video: only for those signed in", { _ = try MovieDetailsParser.parseMovieVideo(from: json(["success": false, "message": "Для просмотра Необходимо авторизоваться"])) }, is: isLoginRequired)
        expectError("video: no links", { _ = try MovieDetailsParser.parseMovieVideo(from: json(["success": false, "message": "Ошибка"])) }, is: isParseJson)
        expectError("video: not an answer", { _ = try MovieDetailsParser.parseMovieVideo(from: "<p>Ошибка</p>") }, is: isParseJson)
        expectError("video: not an mp4", { _ = try MovieDetailsParser.parseMovieVideo(from: json(["url": "[360p]https://example.invalid/v/360.avi"])) }, is: {
            if case .skipLinks = $0 { true } else { false }
        })
    }

    /// The site hides the links in base64 with junk in between: «//_//» and a few signs of its own in base64.
    static func encryptedVideo() throws {
        let encoded = streams.base64Encoded
        let (start, end) = (String(encoded.prefix(20)), String(encoded.dropFirst(20)))

        for junk in ["", "//_//" + "@#".base64Encoded, "//_//" + "@#!".base64Encoded] {
            let video = try MovieDetailsParser.parseMovieVideo(from: json(["url": "#h" + start + junk + end]))
            expect(video.videos.map(\.quality), ["360p", "720p", "1080p", "1080p Ultra"], "encrypted with «\(junk)»: qualities")
            expect(video.videos.first?.urls.map(\.absoluteString), ["https://example.invalid/v/360.mp4"], "encrypted with «\(junk)»: link")
        }
    }

    static func trailer() throws {
        expect(try MovieDetailsParser.parseTrailerId(from: json(["success": true, "code": "<iframe src=\"https://www.youtube.com/embed/abc_DEF-123?autoplay=1\"></iframe>"])), "abc_DEF-123", "trailer: id")
        expectError("trailer: none", { _ = try MovieDetailsParser.parseTrailerId(from: json(["success": false])) }, is: isParseJson)
    }

    // MARK: - Comments and the card over a poster

    static func comments() throws {
        func comment(_ id: Int, indent: Int, text: String, like: String = "", replies: String = "") -> String {
            "<li class=\"comments-tree-item\" data-id=\"\(id)\" data-indent=\"\(indent)\"><div class=\"b-comment\"><img src=\"https://example.invalid/i/a\(id).jpg\"><span class=\"name\">Зритель \(id)</span><span class=\"date\">оставлен 5 мая 2026, 10:00</span><div class=\"text\">\(text)</div>\(like)</div><ol>\(replies)</ol></li>"
        }

        let html = "<ol>" + comment(
            1, indent: 0,
            text: "Раз <b>два</b><br><a href=\"https://example.invalid/films/\">три</a><div class=\"title_spoiler\">Спойлер</div><div class=\"text_spoiler\">тайна</div>",
            like: "<span class=\"b-comment__like_it disabled\" data-likes_num=\"4\"></span>",
            replies: comment(2, indent: 1, text: "Ответ", like: "<span class=\"b-comment__like_it self-disabled\" data-likes_num=\"0\"></span>", replies: comment(3, indent: 2, text: "Ответ на ответ"))
        ) + comment(4, indent: 0, text: "Ещё") + "</ol>"
        let comments = try MovieDetailsParser.parseComments(from: json(["comments": html]))

        expect(comments.map(\.commentId), ["1", "4"], "comments: the top ones")
        expect(comments.first?.replies.map(\.commentId), ["2"], "comments: a reply")
        expect(comments.first?.replies.first?.replies.map(\.commentId), ["3"], "comments: a reply to a reply")
        guard let first = comments.first, let reply = first.replies.first else { return }
        expect(first.author, "Зритель 1", "comments: author")
        expect(first.date, "5 мая 2026, 10:00", "comments: date without «оставлен»")
        expect(first.photo, "https://example.invalid/i/a1.jpg", "comments: photo")
        expect(first.likesCount, 4, "comments: likes")
        expect(first.isLiked, true, "comments: liked already")
        expect(first.selfComment, false, "comments: someone else's")
        expect(reply.selfComment, true, "comments: one's own")
        expect(comments.last?.likesCount, 0, "comments: no likes button")

        func piece(_ run: AttributedString.Runs.Run) -> String { String(first.text[run.range].characters) }
        expect(String(first.text.characters), "Раз два\nтритайна", "comments: text, the spoiler's heading off")
        expect(first.text.runs.filter { $0.inlinePresentationIntent == .stronglyEmphasized }.map(piece), ["два"], "comments: bold")
        expect(first.text.runs.filter { $0.link != nil }.map(piece), ["три"], "comments: link")
        expect(first.text.runs.filter { $0[Comment.SpoilerKey.self] != nil }.map(piece), ["тайна"], "comments: spoiler")
        expect(first.hasSpoilers, true, "comments: has a spoiler")
        expect(reply.hasSpoilers, false, "comments: has none")

        expect(try MovieDetailsParser.parseComments(from: "{\"success\":true}").count, 0, "comments: none")
        expectError("comments: not an answer", { _ = try MovieDetailsParser.parseComments(from: "<p>Ошибка</p>") }, is: isParseJson)
    }

    static func likes() throws {
        let likes = try MovieDetailsParser.parseLikes(from: "<div class=\"b-comment__likescontent_inner\"><ul><li><img src=\"https://example.invalid/i/a1.jpg\" alt=\"Зритель 1\"></li><li><img src=\"https://example.invalid/i/a2.jpg\" alt=\"Зритель 2\"></li></ul></div>")
        expect(likes.map(\.name), ["Зритель 1", "Зритель 2"], "likes: names")
        expect(likes.first?.photo, "https://example.invalid/i/a1.jpg", "likes: photo")
    }

    static func quickInfo() throws {
        let info = try MovieDetailsParser.parseQuickInfo(from: """
        <div class="b-content__bubble_title"><a href="https://example.invalid/films/drama/101-obrazec-2020.html">Образец</a></div>
        <div class="b-content__bubble_rating">Рейтинг: <b>8,1</b> (25)</div>
        <div class="b-content__bubble_text">Начало описания…</div>
        <div class="b-content__bubble_text"><span class="label">Жанр:</span> <a href="/films/drama/">Драмы</a>, <a href="/films/thriller/">Триллеры</a></div>
        <div class="b-content__bubble_str"><span class="label">Режиссер:</span> <span class="item"><a href="/person/7/"><span itemprop="name">Иван Образцов</span></a></span></div>
        <div class="b-content__bubble_str"><span class="label">В ролях:</span></div>
        <div class="b-content__bubble_rates"><span class="imdb">IMDb: <b>7.5</b></span> <span class="kp">Кинопоиск: <b>0</b></span></div>
        """)
        expect(info.title, "Образец", "quick info: title")
        expect(info.description, "Начало описания…", "quick info: description")
        expect(info.rating, 8.1, "quick info: rating with a comma")
        expect(info.imdb, 7.5, "quick info: IMDb")
        expect(info.kinopoisk, nil, "quick info: nought is no rating")
        expect(info.rows, [
            .init(label: "Жанр", values: ["Драмы", "Триллеры"]),
            .init(label: "Режиссер", values: ["Иван Образцов"]),
        ], "quick info: rows, the empty one left out")
        expect(try MovieDetailsParser.parseQuickInfo(from: "").isEmpty, true, "quick info: nothing came")
    }

    // MARK: - People, collections, categories

    static func person() throws {
        func career(_ id: String, _ number: Int) -> String {
            "<div class=\"b-person__career\"><h2 id=\"\(id)\">Роль</h2>\(card(name: "Работа \(number)"))</div>"
        }
        let roles = ["rezhisser", "akter", "prodyuser", "scenarist", "operator", "montazher", "hudozhnik", "aktrisa", "kompozitor"]
        let person = try PeopleParser.parse(from: page("""
        <div class="b-post__title"><h1><span class="t1">Иван Образцов</span> <span class="t2">Ivan Obrazcov</span></h1></div>
        <div class="b-post__infotable_left"><div class="b-sidecover"><a href="https://example.invalid/i/p7-big.jpg"><img src="https://example.invalid/i/p7.jpg"></a></div></div>
        <div class="b-post__infotable_right"><div class="b-post__infotable_right_inner"><table>
          <tr><td class="l"><h2>Карьера</h2>:</td><td>Режиссер, Актер</td></tr>
          <tr><td class="l"><h2>Дата рождения</h2>:</td><td>1 января 1950</td></tr>
          <tr><td class="l"><h2>Место рождения</h2>:</td><td>Город</td></tr>
          <tr><td class="l"><h2>Дата смерти</h2>:</td><td>2 января 2020</td></tr>
          <tr><td class="l"><h2>Место смерти</h2>:</td><td>Другой город</td></tr>
          <tr><td class="l"><h2>Рост</h2>:</td><td>1.80 м</td></tr>
          <tr><td colspan="2">Прочее</td></tr>
        </table></div></div>
        \(roles.enumerated().map { career($0.element, $0.offset) }.joined())
        \(career("neizvestno", 99))
        """))
        expect(person.nameRu, "Иван Образцов", "person: name")
        expect(person.nameOrig, "Ivan Obrazcov", "person: original name")
        expect(person.hphoto, "https://example.invalid/i/p7-big.jpg", "person: large photo")
        expect(person.photo, "https://example.invalid/i/p7.jpg", "person: photo")
        expect(person.career, "Режиссер, Актер", "person: career")
        expect(person.birthDate, "1 января 1950", "person: born")
        expect(person.birthPlace, "Город", "person: born in")
        expect(person.deathDate, "2 января 2020", "person: died")
        expect(person.deathPlace, "Другой город", "person: died in")
        expect(person.height, "1.80 м", "person: height")
        let works = [
            person.directorMovies, person.actorMovies, person.producerMovies, person.screenwriterMovies, person.operatorMovies,
            person.editorMovies, person.artistMovies, person.actressMovies, person.composerMovies,
        ]
        for (number, movies) in works.enumerated() {
            expect(movies?.map(\.name), ["Работа \(number)"], "person: \(roles[number])")
        }

        let plain = try PeopleParser.parse(from: page("""
        <div class="b-post__title"><span class="t1">Анна Примерова</span></div>
        <div class="b-post__infotable_left"><div class="b-sidecover"><a href="/i/b.jpg"><img src="/i/s.jpg"></a></div></div>
        """))
        expect(plain.nameOrig, nil, "person: no original name")
        expect(plain.birthDate, nil, "person: nothing known")
        expect(plain.actressMovies, nil, "person: no titles")
    }

    static func collections() throws {
        let collections = try CollectionsParser.parseCollections(from: page("""
        <div class="b-content__collections_item" data-url="https://example.invalid/collections/9-pro-obrazcy/">
          <img src="https://example.invalid/i/c9.jpg"><div class="num hd-tooltip">25</div>
          <div class="title-layer"><a class="title" href="https://example.invalid/collections/9-pro-obrazcy/">Про образцы</a></div>
        </div>
        """))
        expect(collections.map(\.collectionId), ["9-pro-obrazcy/"], "collections: id")
        expect(collections.map(\.name), ["Про образцы"], "collections: name")
        expect(collections.map(\.poster), ["https://example.invalid/i/c9.jpg"], "collections: picture")
        expect(collections.map(\.count), [25], "collections: count")
    }

    static func categories() throws {
        let types = try SearchParser.parseCategories(from: page("""
        <ul class="b-topnav">
          <li class="b-topnav__item"><a class="b-topnav__item-link" href="https://example.invalid/films/">Фильмы</a>
            <div class="b-topnav__sub">
              <ul class="left"><li><a href="/films/thriller/">Триллеры</a></li><li><a href="/films/western/">Вестерны</a></li><li><a href="/films/drama/">Драмы</a></li></ul>
              <div class="b-topnav__findbest_block">Найти лучшие фильмы
                <select class="select-category"><option value="/films/best/western/">Вестерны</option><option value="/films/best/">любого жанра</option><option value="/films/best/drama/">Драмы</option></select>
                <select class="select-year"><option value="2024">за 2024 год</option><option value="0">за все время</option><option value="2026">за 2026 год</option><option value="">—</option></select>
              </div>
            </div>
          </li>
          <li class="b-topnav__item single"><a class="b-topnav__item-link" href="/announce/">Анонсы</a></li>
        </ul>
        """))
        expect(types.map(\.name), ["Фильмы"], "categories: those with genres")
        expect(types.map(\.typeId), ["films/"], "categories: id")
        expect(types.first?.genres.map(\.name), ["Вестерны", "Драмы", "Триллеры"], "categories: genres by the alphabet")
        expect(types.first?.genres.first?.genreId, "films/western/", "categories: genre's id")
        expect(types.first?.best.name, "Найти лучшие фильмы", "categories: the best")
        expect(types.first?.best.genres.map(\.genreId), ["films/best/", "films/best/western/", "films/best/drama/"], "categories: any genre first")
        expect(types.first?.best.years.map(\.year), [0, 2026, 2024], "categories: all time, then the newest")
    }

    // MARK: - The account

    static func watchingLater() throws {
        func line(_ id: Int, info: String, view: String) -> String {
            """
            <div class="b-videosaves__list_item" id="videosave-\(id)">
              <div class="td date">05-05-2026</div>
              <div class="td title"><a href="https://example.invalid/series/comedy/102-vtoroy.html" data-cover_url="https://example.invalid/i/102.jpg">Второй</a> <small>(Сериал)</small></div>
              <div class="td info">\(info)</div>
              <div class="td controls"><a class="\(view)" data-id="\(id)"></a><a class="i-sprt delete" data-id="\(id)"></a></div>
            </div>
            """
        }
        let movies = try AccountParser.parseWatchingLaterMovies(from: page("""
        <div class="b-videosaves__list_item">Заголовок таблицы</div>
        \(line(77, info: "2 сезон 5 серия (Дубляж) <span class=\"info-holder\"><a href=\"#\">смотреть ещё 1 серию</a></span>", view: "i-sprt view"))
        \(line(78, info: "2 сезон 6 серия (Дубляж)", view: "i-sprt view watched"))
        """))
        expect(movies.map(\.dataId), ["77", "78"], "continue watching: lines without the heading")
        expect(movies.first?.watchLaterId, "series/comedy/102-vtoroy.html", "continue watching: title's id")
        expect(movies.first?.name, "Второй", "continue watching: name")
        expect(movies.first?.details, "(Сериал)", "continue watching: details")
        expect(movies.first?.cover, "https://example.invalid/i/102.jpg", "continue watching: cover")
        expect(movies.first?.date, "05-05-2026", "continue watching: date")
        expect(movies.map { $0.watchingInfo.trimmingCharacters(in: .whitespaces) }, ["2 сезон 5 серия (Дубляж)", "2 сезон 6 серия (Дубляж)"], "continue watching: the place without the button")
        expect(movies.map { EpisodePlace($0.watchingInfo) }, [EpisodePlace(season: 2, episode: 5), EpisodePlace(season: 2, episode: 6)], "continue watching: the place by number")
        expect(movies.map(\.buttonText), ["смотреть ещё 1 серию", nil], "continue watching: button")
        expect(movies.map(\.watched), [false, true], "continue watching: watched")
    }

    static func seriesUpdates() throws {
        func item(_ voice: String, tracked: Bool) -> String {
            "<li class=\"b-seriesupdate__block_list_item\(tracked ? " tracked" : "")\"><div class=\"cell cell-1\"><a class=\"b-seriesupdate__block_list_link\" href=\"/series/comedy/102-vtoroy.html\">Второй</a> <span class=\"season\">(2 сезон)</span></div><div class=\"cell cell-2\">5 серия\(voice)</div></li>"
        }
        let groups = try AccountParser.parseSeriesUpdates(from: page("""
        <div class="b-seriesupdate__block"><div class="b-seriesupdate__block_date">Сегодня, 5 мая <a class="act">Свернуть</a></div><ul>
          \(item(" <i>(Дубляж)</i>", tracked: true))
          \(item(" <i>(Другая студия) <span class=\"b-content__inline_item-prem-label\"></span></i>", tracked: false))
          \(item("", tracked: false))
        </ul></div>
        <div class="b-seriesupdate__block"><div class="b-seriesupdate__block_date">Вчера</div><ul></ul></div>
        """))
        expect(groups.map(\.date), ["Сегодня, 5 мая"], "updates: the day without its button, empty days left out")
        let items = groups.first?.releasedEpisodes ?? []
        expect(items.map(\.seriesId), Array(repeating: "series/comedy/102-vtoroy.html", count: 3), "updates: ids")
        expect(items.map(\.seriesName), Array(repeating: "Второй", count: 3), "updates: names")
        expect(items.map(\.season), Array(repeating: "(2 сезон)", count: 3), "updates: season")
        expect(items.map { $0.releasedEpisode.trimmingCharacters(in: .whitespaces) }, Array(repeating: "5 серия", count: 3), "updates: episode without the voice acting")
        expect(items.map(\.chosenVoiceActing), ["(Дубляж)", "(Другая студия)", ""], "updates: voice acting")
        expect(items.map(\.isChosenVoiceActingPremium), [false, true, false], "updates: paid voice acting")
        expect(items.map(\.tracked), [true, false, false], "updates: followed")
        expect(items.first?.place, EpisodePlace(season: 2, episode: 5), "updates: the place by number")
    }

    static func account() throws {
        expect(try AccountParser.parseUserId(from: page("<input type=\"hidden\" id=\"member_user_id\" value=\"555\">")), "555", "account: number")
        expectError("account: signed out", { _ = try AccountParser.parseUserId(from: page("")) }, is: {
            if case .unknown = $0 { true } else { false }
        })

        let member = "<input type=\"hidden\" id=\"member_user_id\" value=\"555\">"
        func premium(_ body: String) throws -> PremiumMark { try AccountParser.parsePremium(from: page(body)) }
        expect(try premium(member + "<div class=\"b-tophead-premuser\">Осталось <b>30 дней</b></div>"), .days(30), "premium: days left on the account's page")
        let offer = "<ul><li><a class=\"btn-prem\" href=\"/payments/\">Перейти на Premium</a></li></ul>"
        expect(try premium(member + offer), .absent, "premium: the account has none")
        expect(try premium(member + offer + "<div class=\"b-tophead-premuser\">Осталось <b>3 дня</b></div>"), .days(3), "premium: days left beside an offer")
        let isUnknown: @MainActor (VideoLibError) -> Bool = { if case .unknown = $0 { true } else { false } }
        expectError("premium: not signed in", { _ = try premium(offer) }, is: isUnknown)
        expectError("premium: neither days nor an offer", { _ = try premium(member) }, is: isUnknown)
        expectError("premium: a mark without days", { _ = try premium(member + "<div class=\"b-tophead-premuser\">Скоро</div>") }, is: isUnknown)
        expectError("premium: the sign-in page", { _ = try premium(signIn) }, is: isLoginRequired)

        func profile(_ avatar: String) throws -> SiteProfile {
            try AccountParser.parseProfile(from: page("""
            <div id="avatar-profile"><img src="\(avatar)"></div>
            <div class="b-profile_input-group"><label>Почта</label><div>nikto@example.invalid</div></div>
            <div class="b-profile_input-group"><label> Никнейм </label><div> zritel </div></div>
            """))
        }
        expect(try profile("https://example.invalid/i/ava555.jpg"), SiteProfile(nickname: "zritel", avatar: "https://example.invalid/i/ava555.jpg"), "account: nickname and avatar")
        expect(try profile("https://example.invalid/i/noavatar.png").avatar, nil, "account: the stand-in picture is no avatar")

        let bookmarks = try AccountParser.parseBookmarks(from: page("""
        <div class="b-favorites_content__cats_list_item" data-cat_id="11"><a><span class="name">Посмотреть</span> <span class="num-holder">(<b class="fb-1">3</b>)</span></a></div>
        """))
        expect(bookmarks.map(\.bookmarkId), [11], "bookmark folders: id")
        expect(bookmarks.map(\.name), ["Посмотреть"], "bookmark folders: name")
        expect(bookmarks.map(\.count), [3], "bookmark folders: count")
        expect(bookmarks.map(\.isChecked), [nil], "bookmark folders: no tick here")
    }

    // MARK: - Thumbnails of the player's timeline

    static func thumbnails() throws {
        let address = URL(string: "https://example.invalid/thumbs/101/list.vtt")!
        func parse(_ text: String) throws -> WebVTT { try WebVTTParser.parse(text, from: address) }

        let vtt = try parse("WEBVTT\r\n\r\n00:00.000 --> 00:05.000\r\n1.jpg#xywh=0,0,160,90\r\n\r\n2\r\n00:00:05.000 --> 00:00:10.500\r\n/other/2.jpg#xywh=160,0,160,90\r\n\r\n01:00:00.000 --> 01:00:05.000\r\nhttps://pics.example.invalid/3.jpg")
        expect(vtt.cues.map(\.timing), [.init(start: 0, end: 5000), .init(start: 5000, end: 10500), .init(start: 3_600_000, end: 3_605_000)], "thumbnails: times")
        expect(vtt.cues.map(\.imageUrl), ["https://example.invalid/thumbs/101/1.jpg", "https://example.invalid/other/2.jpg", "https://pics.example.invalid/3.jpg"], "thumbnails: pictures beside the list, from the root, elsewhere")
        expect(vtt.cues.map(\.frame), [CGRect(x: 0, y: 0, width: 160, height: 90), CGRect(x: 160, y: 0, width: 160, height: 90), nil], "thumbnails: frames")
        expect(vtt.cue(at: 7)?.timing.start, 5000, "thumbnails: at a moment")
        expect(vtt.cue(at: 60), nil, "thumbnails: none at a moment")
        expect(try parse("WEBVTT").cues.count, 0, "thumbnails: empty")
        expectError("thumbnails: not a list", { _ = try parse("<html></html>") }, is: isParseJson)
    }
}
