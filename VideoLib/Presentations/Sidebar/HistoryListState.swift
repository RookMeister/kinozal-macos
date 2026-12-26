import Observation

/// How «История» was left: kept while the app is open, whatever screen is shown. Another account starts anew.
@MainActor
@Observable
final class HistoryListState {
    static let shared = HistoryListState()

    var folds = HistoryFolds()
    /// The entries whose episodes are shown.
    var opened: Set<String> = []
    /// What's looked for.
    var query = ""
    @ObservationIgnored private var account: String??

    func use(_ account: String?) {
        if let known = self.account, known != account { (folds, opened, query) = (HistoryFolds(), [], "") }
        self.account = account
    }
}
