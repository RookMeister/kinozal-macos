import Alamofire
import Defaults
import Dependencies
import Foundation
import SwiftSoup

struct AccountRepositoryImpl: AccountRepository {
    @Dependency(\.session) private var session

    private func authorize(_ convertible: AccountService, function: String) async throws {
        try await session.json(convertible, function: function) { json in
            let success: Bool = try json.require("success")

            guard success else {
                if let message = try? json.require("message") as String,
                   !message.isEmpty
                {
                    if let document = try? SwiftSoup.parseHTML(
                        message,
                        Defaults[.mirror].absoluteString
                    ) {
                        if let messages = try? document.select("ul").first()?.select("li").map({ li in try li.text() }), !messages.isEmpty {
                            throw VideoLibError.site(messages)
                        } else if let messages = try? document.text().split(whereSeparator: \.isNewline).map(String.init), !messages.isEmpty {
                            throw VideoLibError.site(messages)
                        }
                    }

                    throw VideoLibError.site(message.split(whereSeparator: \.isNewline).map(String.init))
                } else if let messages = try? json.require("message") as [String: String], !messages.isEmpty {
                    throw VideoLibError.site(Array(messages.values))
                } else {
                    throw VideoLibError.unknown
                }
            }
        }
    }

    private func bookmarksByCategory(id: Int, filter: String, genre: Int, page: Int) async throws -> [MovieSimple] {
        try await session.string(AccountService.getBookmarksByCategory(id: id, filter: filter, genre: genre, page: page)) { try MovieListsParser.parse(from: $0).1 }
    }

    func signIn(login: String, password: String) async throws {
        try await authorize(.signIn(login: login, password: password), function: "signIn")

        // «success» alone isn't a signed-in account: without the account's cookies the login or the password was wrong.
        guard CookiesManager.hasAccountCookies(for: Defaults[.mirror]) else {
            throw VideoLibError.site(["Неверный логин или пароль."])
        }
    }

    func signUp(email: String, login: String, password: String, verifyCode: String, step: Int) async throws {
        try await authorize(.signUp(email: email, login: login, password: password, verifyCode: verifyCode, step: step), function: "signUp")
    }

    func restore(login: String) async throws -> String? {
        try await session.string(AccountService.restore(login: login.trim()), parse: AccountParser.checkRestore)
    }

    func logout() async throws -> Bool {
        try await session.perform(AccountService.logout)
    }

    func getWatchingLaterMovies() async throws -> [MovieWatchLater] {
        try await session.string(AccountService.getWatchingLaterMovies, parse: AccountParser.parseWatchingLaterMovies)
    }

    func saveWatchingState(voiceActing: MovieVoiceActing, season: MovieSeason?, episode: MovieEpisode?, position: Int?, total: Int?) async throws -> Bool {
        defer { SiteRevision.bump() }
        return try await session.success(AccountService.sendWatching(postId: voiceActing.voiceId, translatorId: voiceActing.translatorId, season: season?.seasonId, episode: episode?.episodeId, currentTime: position, duration: total != 1 ? total : nil), function: "saveWatchingState")
    }

    func switchWatchedItem(item: MovieWatchLater) async throws -> Bool {
        defer { SiteRevision.bump() }
        return try await session.success(AccountService.switchWatchedItem(id: item.dataId), function: "switchWatchedItem")
    }

    func removeWatchingItem(item: MovieWatchLater) async throws -> Bool {
        defer { SiteRevision.bump() }
        return try await session.success(AccountService.removeWatchingItem(id: item.dataId), function: "removeWatchingItem")
    }

    func getProfile() async throws -> SiteProfile {
        // The account's number is in every page's header; its page has the nickname and the avatar.
        let userId = try await session.string(AccountService.getSeriesUpdates, parse: AccountParser.parseUserId)
        return try await session.string(AccountService.getProfile(userId: userId), parse: AccountParser.parseProfile)
    }

    func getPremium() async throws -> PremiumMark {
        try await session.string(AccountService.getPremium, parse: AccountParser.parsePremium)
    }

    func getSeriesUpdates() async throws -> [SeriesUpdateGroup] {
        try await session.string(AccountService.getSeriesUpdates, parse: AccountParser.parseSeriesUpdates)
    }

    func getBookmarks() async throws -> [Bookmark] {
        try await session.string(AccountService.getBookmarks, parse: AccountParser.parseBookmarks)
    }

    func getBookmarksByCategoryAdded(id: Int, genre: Int, page: Int) async throws -> [MovieSimple] {
        try await bookmarksByCategory(id: id, filter: "added", genre: genre, page: page)
    }

    func getBookmarksByCategoryYear(id: Int, genre: Int, page: Int) async throws -> [MovieSimple] {
        try await bookmarksByCategory(id: id, filter: "year", genre: genre, page: page)
    }

    func getBookmarksByCategoryPopular(id: Int, genre: Int, page: Int) async throws -> [MovieSimple] {
        try await bookmarksByCategory(id: id, filter: "popular", genre: genre, page: page)
    }

    func createBookmarksCategory(name: String) async throws -> Bookmark {
        defer { SiteRevision.bump() }
        return try await session.json(AccountService.createBookmarkCategory(name: name), function: "createBookmarksCategory") { json in
            try Bookmark(bookmarkId: json.require("id"), name: name, count: 0)
        }
    }

    func changeBookmarksCategoryName(id: Int, newName: String) async throws -> Bool {
        defer { SiteRevision.bump() }
        return try await session.success(AccountService.changeBookmarkCategoryName(newName: newName, catId: id), function: "changeBookmarksCategoryName")
    }

    func deleteBookmarksCategory(id: Int) async throws -> Bool {
        defer { SiteRevision.bump() }
        return try await session.perform(AccountService.deleteBookmarkCategory(catId: id))
    }

    func addToBookmarks(movieId: String, bookmarkUserCategory: Int) async throws -> Bool {
        defer { SiteRevision.bump() }
        return try await session.success(AccountService.addToBookmarks(movieId: movieId, catId: bookmarkUserCategory), function: "addToBookmarks")
    }

    func removeFromBookmarks(movies: [String], bookmarkUserCategory: Int) async throws -> Bool {
        defer { SiteRevision.bump() }
        return try await session.success(AccountService.removeFromBookmarks(movies: movies, catId: bookmarkUserCategory), function: "removeFromBookmarks")
    }

    func moveBetweenBookmarks(movies: [String], fromBookmarkUserCategory: Int, toBookmarkUserCategory: Int) async throws -> Int {
        defer { SiteRevision.bump() }
        return try await session.json(AccountService.moveBetweenBookmarks(movies: movies, fromCatId: fromBookmarkUserCategory, toCatId: toBookmarkUserCategory), function: "moveBetweenBookmarks") { json in
            try json.require("moved")
        }
    }

    func reorderBookmarksCategories(newOrder: [Bookmark]) async throws -> Bool {
        defer { SiteRevision.bump() }
        return try await session.success(AccountService.reorderBookmarksCategories(newOrder: newOrder), function: "reorderBookmarksCategories")
    }

    func getVersion() async throws -> String {
        try await session.json(AccountService.getVersion, function: "getVersion") { json in
            try json.require("version")
        }
    }
}
