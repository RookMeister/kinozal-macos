import Alamofire
import Dependencies
import Foundation

struct MovieDetailsRepository: Sendable {
    @Dependency(\.session) private var session

    /// The player's data: from the address the page gives, or by the title's number.
    private func player(url: String?, form: Parameters) -> SiteRequest {
        if let url { SiteRequest(path: url) } else { SiteRequest(path: "ajax/get_cdn_series/", form: form, timestamped: true) }
    }

    private func comments(movieId: String, page: Int = 1, commentId: String = "0") async -> SiteRequest {
        let skin = await SiteSkin.shared.value(using: session)
        return SiteRequest(
            path: "ajax/get_comments/",
            query: ["news_id": movieId, "cstart": page, "type": 0, "comment_id": commentId, "skin": skin ?? "videolib"],
            timestamped: true
        )
    }

    private func movieDetailsPage<T>(movieId: String, function: String = #function, parse: (String) throws -> T) async throws -> T {
        let parts = movieId.pathParts

        guard parts.count == 3 else {
            throw invalidInput(functionName: function)
        }

        return try await session.string(SiteRequest(path: parts.joined(separator: "/")), parse: parse)
    }

    func getMovieDetails(movieId: String) async throws -> MovieDetailed {
        try await movieDetailsPage(movieId: movieId) { res in
            try MovieDetailsParser.parseMovieDetails(from: res, movieId: movieId)
        }
    }

    func getMovieBookmarks(movieId: String) async throws -> [Bookmark] {
        try await movieDetailsPage(movieId: movieId, parse: MovieDetailsParser.parseBookmarks)
    }

    func getMovieVideo(voiceActing: MovieVoiceActing, season: MovieSeason?, episode: MovieEpisode?, favs: String) async throws -> MovieVideo {
        var form: Parameters = ["id": voiceActing.voiceId, "translator_id": voiceActing.translatorId, "favs": favs, "action": "get_movie"]
        let marks = ["is_camrip": voiceActing.isCamrip, "is_ads": voiceActing.isAds, "is_director": voiceActing.isDirector]
        for (name, value) in marks where !value.isEmpty {
            form[name] = value
        }

        if let season, let episode {
            form["season"] = season.seasonId
            form["episode"] = episode.episodeId
            form["action"] = "get_stream"
        }

        return try await session.string(player(url: episode?.url ?? voiceActing.url, form: form), parse: MovieDetailsParser.parseMovieVideo)
    }

    @concurrent
    func getMovieThumbnails(path: String) async throws -> WebVTT {
        try await handlingErrors {
            let path = path.substringBeforeLast("/", includeSeparator: true).substringAfter("/")
            let response = await session.request(SiteRequest(path: path, timestamped: true))
                .validate(statusCode: 200 ..< 400)
                .serializingString()
                .response

            let string = try response.result.get()

            guard let url = response.request?.url else {
                throw VideoLibError.parseJson("getMovieThumbnails", "url or string")
            }

            return try WebVTTParser.parse(string, from: url)
        }
    }

    func getSeriesSeasons(movieId: String, voiceActing: MovieVoiceActing, favs: String) async throws -> [MovieSeason] {
        // The site knows it by its number: to a page's address it answers with an error.
        let form: Parameters = ["id": movieId.id ?? movieId, "translator_id": voiceActing.translatorId, "action": "get_episodes", "favs": favs]
        return try await session.string(player(url: voiceActing.url, form: form), parse: MovieDetailsParser.parseSeriesSeasons)
    }

    func getCommentsPage(movieId: String, page: Int) async throws -> [Comment] {
        try await session.string(comments(movieId: movieId, page: page), parse: MovieDetailsParser.parseComments)
    }

    func getComment(movieId: String, commentId: String) async throws -> Comment {
        try await session.string(comments(movieId: movieId, commentId: commentId)) { res in
            try MovieDetailsParser.parseComments(from: res).lazy.compactMap { $0.findComment(commentId) }.first.orThrow()
        }
    }

    func toggleLikeComment(id: String) async throws -> (Int, Bool) {
        try await session.json(SiteRequest(path: "engine/ajax/comments_like.php", form: ["id": id]), function: "toggleLikeComment") { json in
            let count: Int = try json.require("count")
            let type: String = try json.require("type")

            return (count, type == "plus")
        }
    }

    func getMovieTrailerId(id: String) async throws -> String {
        try await session.string(SiteRequest(path: "engine/ajax/gettrailervideo.php", form: ["id": id]), parse: MovieDetailsParser.parseTrailerId)
    }

    func getQuickInfo(id: String) async throws -> QuickInfo {
        try await session.string(SiteRequest(path: "engine/ajax/quick_content.php", form: ["id": id, "is_touch": 1]), parse: MovieDetailsParser.parseQuickInfo)
    }

    func getLikes(id: String) async throws -> [Like] {
        try await session.json(SiteRequest(path: "ajax/comments_likes/", form: ["comment_id": id]), function: "getLikes") { json in
            try MovieDetailsParser.parseLikes(from: json.require("message"))
        }
    }

    func rate(id: String, rating: Int) async throws -> (Float?, String?)? {
        let skin = await SiteSkin.shared.value(using: session)
        return try await session.json(SiteRequest(path: "engine/ajax/rating.php", form: ["news_id": id, "go_rate": rating, "skin": skin ?? "videolib"]), function: "rate") { json in
            let success: Bool = try json.require("success")

            guard success else {
                return nil
            }

            let num: String? = json["num"]
            let votes: String? = json["votes"]

            return (Float(num ?? ""), votes?.shortNumber)
        }
    }
}

extension MovieDetailsRepository: DependencyKey {
    static let liveValue = MovieDetailsRepository()
}

extension DependencyValues {
    var movieDetailsRepository: MovieDetailsRepository {
        get { self[MovieDetailsRepository.self] }
        set { self[MovieDetailsRepository.self] = newValue }
    }
}
