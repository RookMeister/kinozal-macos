import Alamofire
import Defaults
import Foundation

/// A request to the site: a path at the address the user entered, with the app's headers.
struct SiteRequest: URLRequestConvertible {
    var path: String
    var query: Parameters = [:]
    /// The fields of a POST; nil: a GET.
    var form: Parameters?
    /// The time of sending in the query (`t`), as the site's own pages do.
    var timestamped = false
    var cachePolicy: URLRequest.CachePolicy?

    /// The main page as it is now, not the one from before (the premium may have just been paid).
    static let freshMainPage = SiteRequest(path: "", cachePolicy: .reloadIgnoringLocalCacheData)

    /// A page of a list, in the order asked for, of all kinds of title (0) or one.
    static func list(_ path: String, filter: String, genre: Int = 0, page: Int) -> SiteRequest {
        var request = SiteRequest(path: path.page(page), query: ["filter": filter])
        if genre != 0 { request.query["genre"] = genre }
        return request
    }

    func asURLRequest() throws -> URLRequest {
        var request = URLRequest(url: Defaults[.mirror].appending(path: path, directoryHint: .notDirectory))
        request.method = form == nil ? .get : .post
        request.headers = Const.headers
        if let cachePolicy { request.cachePolicy = cachePolicy }

        var query = query
        if timestamped { query["t"] = Int(Date().timeIntervalSince1970 * 1000) }

        request = try URLEncoding.queryString.encode(request, with: query)
        return try URLEncoding.httpBody.encode(request, with: form)
    }
}
