import Alamofire
import Defaults
import Dependencies
import Foundation
import SwiftSoup

struct AccountRepository: Sendable {
    @Dependency(\.session) private var session

    /// A change of the bookmark folders: one address for all of them, told apart by the action.
    private func bookmarks(_ action: String, _ fields: Parameters) -> SiteRequest {
        SiteRequest(path: "ajax/favorites/", form: fields.merging(["action": action]) { $1 })
    }

    private func authorize(_ request: SiteRequest, function: String) async throws {
        try await session.json(request, function: function) { json in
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

    func signIn(login: String, password: String) async throws {
        try await authorize(SiteRequest(path: "ajax/login/", form: ["login_name": login, "login_password": password, "login_not_save": 0]), function: "signIn")

        // «success» alone isn't a signed-in account: without the account's cookies the login or the password was wrong.
        guard CookiesManager.hasAccountCookies(for: Defaults[.mirror]) else {
            throw VideoLibError.site(["Неверный логин или пароль."])
        }
    }

    func logout() async throws -> Bool {
        try await session.perform(SiteRequest(path: "logout/"))
    }

    func getWatchingLaterMovies() async throws -> [MovieWatchLater] {
        try await session.string(SiteRequest(path: "continue/"), parse: AccountParser.parseWatchingLaterMovies)
    }

    func saveWatchingState(voiceActing: MovieVoiceActing, season: MovieSeason?, episode: MovieEpisode?, position: Int?, total: Int?) async throws -> Bool {
        defer { SiteRevision.bump() }
        var form: Parameters = [
            "post_id": voiceActing.voiceId,
            "translator_id": voiceActing.translatorId,
            "season": season?.seasonId ?? "0",
            "episode": episode?.episodeId ?? "0",
        ]
        form["current_time"] = position
        form["duration"] = total != 1 ? total : nil

        return try await session.success(SiteRequest(path: "ajax/send_save/", form: form, timestamped: true), function: "saveWatchingState")
    }

    func switchWatchedItem(item: MovieWatchLater) async throws -> Bool {
        defer { SiteRevision.bump() }
        return try await session.success(SiteRequest(path: "engine/ajax/cdn_saves_view.php", form: ["id": item.dataId]), function: "switchWatchedItem")
    }

    func removeWatchingItem(item: MovieWatchLater) async throws -> Bool {
        defer { SiteRevision.bump() }
        return try await session.success(SiteRequest(path: "engine/ajax/cdn_saves_remove.php", form: ["id": item.dataId]), function: "removeWatchingItem")
    }

    func getProfile() async throws -> SiteProfile {
        // The account's number is in every page's header; its page has the nickname and the avatar.
        let userId = try await session.string(SiteRequest(path: ""), parse: AccountParser.parseUserId)
        return try await session.string(SiteRequest(path: "user/\(userId)/"), parse: AccountParser.parseProfile)
    }

    func getPremium() async throws -> PremiumMark {
        try await session.string(SiteRequest.freshMainPage, parse: AccountParser.parsePremium)
    }

    func getSeriesUpdates() async throws -> [SeriesUpdateGroup] {
        try await session.string(SiteRequest(path: ""), parse: AccountParser.parseSeriesUpdates)
    }

    func getBookmarks() async throws -> [Bookmark] {
        try await session.string(SiteRequest(path: "favorites/"), parse: AccountParser.parseBookmarks)
    }

    func getBookmarksByCategory(id: Int, filter: BookmarkFilters = .added, genre: Int = 0, page: Int) async throws -> [MovieSimple] {
        try await session.string(SiteRequest.list("favorites/\(id)/", filter: filter.siteName, genre: genre, page: page)) { try MovieListsParser.parse(from: $0).1 }
    }

    func createBookmarksCategory(name: String) async throws -> Bookmark {
        defer { SiteRevision.bump() }
        return try await session.json(bookmarks("add_cat", ["name": name]), function: "createBookmarksCategory") { json in
            try Bookmark(bookmarkId: json.require("id"), name: name, count: 0)
        }
    }

    func changeBookmarksCategoryName(id: Int, newName: String) async throws -> Bool {
        defer { SiteRevision.bump() }
        return try await session.success(bookmarks("change_cat_name", ["name": newName, "cat_id": id]), function: "changeBookmarksCategoryName")
    }

    func deleteBookmarksCategory(id: Int) async throws -> Bool {
        defer { SiteRevision.bump() }
        return try await session.perform(bookmarks("remove_cat", ["cat_id": id]))
    }

    func addToBookmarks(movieId: String, bookmarkUserCategory: Int) async throws -> Bool {
        defer { SiteRevision.bump() }
        return try await session.success(bookmarks("add_post", ["post_id": movieId, "cat_id": bookmarkUserCategory]), function: "addToBookmarks")
    }

    func removeFromBookmarks(movies: [String], bookmarkUserCategory: Int) async throws -> Bool {
        defer { SiteRevision.bump() }
        return try await session.success(bookmarks("remove_items", ["items": movies, "cat_id": bookmarkUserCategory]), function: "removeFromBookmarks")
    }

    func moveBetweenBookmarks(movies: [String], fromBookmarkUserCategory: Int, toBookmarkUserCategory: Int) async throws -> Int {
        defer { SiteRevision.bump() }
        return try await session.json(bookmarks("change_items_cat", ["from_cat_id": fromBookmarkUserCategory, "to_cat_id": toBookmarkUserCategory, "items": movies]), function: "moveBetweenBookmarks") { json in
            try json.require("moved")
        }
    }

    func getVersion() async throws -> String {
        try await session.json(SiteRequest(path: "get.videolib_android_app_updates"), function: "getVersion") { json in
            try json.require("version")
        }
    }
}

extension AccountRepository: DependencyKey {
    static let liveValue = AccountRepository()
}

extension DependencyValues {
    var accountRepository: AccountRepository {
        get { self[AccountRepository.self] }
        set { self[AccountRepository.self] = newValue }
    }
}
