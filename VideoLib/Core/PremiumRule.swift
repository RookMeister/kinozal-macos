import Foundation

/// What the site says of the premium on a signed-in account's page.
enum PremiumMark: Equatable, Sendable {
    /// Days left.
    case days(Int)
    case absent
}

/// Whether the site's sections are open to the account that's signed in.
enum PremiumGate: String, Sendable {
    case open
    /// Just signed in: closed until the site has said whether there's premium.
    case unchecked
    /// The site said there's none: closed until it's bought.
    case missing
}

/// Without premium only the downloads and what's kept on this Mac stay. On its own (Foundation only) so scripts/tests can
/// check it. A page that didn't come or couldn't be read never gets here: it changes nothing.
enum PremiumRule {
    private static let day: TimeInterval = 86400

    static func paidUntil(days: Int, now: Date) -> Date {
        now.addingTimeInterval(Double(days) * day)
    }

    /// `paidUntil`: as the site last said for this account. Premium gone well before it is more likely a page that has
    /// changed than a subscription that has ended: an account let in stays in until then.
    static func gate(_ current: PremiumGate, _ mark: PremiumMark, paidUntil: Date?, now: Date) -> PremiumGate {
        switch mark {
        case .days:
            return .open
        case .absent:
            if current == .open, let paidUntil, now < paidUntil.addingTimeInterval(-day) { return .open }
            return .missing
        }
    }
}
