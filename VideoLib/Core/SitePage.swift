import Foundation

/// Telling the site's own page from anything else at an address (SiteAddressCheck): no names, only the marks of its
/// pages that the app reads. On its own (Foundation only) so scripts/tests can check it.
enum SitePage {
    /// The catalog's top menu and title cards (KinoZal's parsers read both). Another site, a parked domain or a «this
    /// mirror is closed» page has neither.
    static let siteMarks = ["b-topnav", "b-content__inline_item"]

    /// The site's sign-in page, what it shows at every address until one signs in: the form the app signs in
    /// through (AccountRepository posts these fields to this path).
    static let signInMarks = ["action=\"/ajax/login/\"", "name=\"login_name\"", "name=\"login_password\""]

    /// Whether a page is the site's own: its catalog or its sign-in page, every mark of one of them there.
    static func isTheSite(html: String) -> Bool {
        siteMarks.allSatisfy { html.contains($0) } || signInMarks.allSatisfy { html.contains($0) }
    }

}
