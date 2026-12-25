import Defaults
import Dependencies
import Foundation

extension Defaults.Keys {
    /// What the site found by the names in the import (`SameViewing.Question.key` → the numbers of titles). Empty: none.
    static let importAnswers = Key<[String: [String]]>("import_answers", default: [:])
}

/// Tells which imported titles are the journal's own when their names don't: the file has the original ones, the journal
/// the Russian ones. Only the site's search is asked, no page is opened and nothing is sent. Each name once, one at a time.
@MainActor
enum ImportedNames {
    /// In one go; the rest when «История» is opened again.
    private static let most = 10

    /// `questions`: as they are at the moment, since an answer may settle several.
    static func load(_ questions: () -> [SameViewing.Question]) async {
        @Dependency(\.searchRepository) var searchRepository
        let account = Defaults[.historyAccount]
        var unread: Set<String> = []
        for _ in 0 ..< most {
            // The synchronization finds the titles itself.
            guard !Task.isCancelled, canAsk(account), !ImportSync.shared.isRunning else { return }
            guard let question = questions().first(where: { Defaults[.importAnswers][$0.key] == nil && !unread.contains($0.key) }) else { return }
            do {
                let cards = try await ImportPacer.$current.withValue(ImportPacer(.quiet)) { try await searchRepository.search(query: question.name, page: 1) }
                // Another account's answers are kept apart.
                guard canAsk(account) else { return }
                Defaults[.importAnswers][question.key] = SameViewing.answer(cards.compactMap { card in
                    card.movieId.id.map { .init(id: $0, name: card.name ?? "", isSeries: isSeries(card.cat)) }
                }, isSeries: question.isSeries)
            } catch where ImportSync.isUnreadable(error) {
                unread.insert(question.key)
                guard unread.count < 3 else { return }
            } catch {
                // The site doesn't answer: another time.
                return
            }
        }
    }

    /// Anime and cartoons are of either kind.
    private static func isSeries(_ kind: MovieSimple.Cat?) -> Bool? {
        switch kind {
        case .series: true
        case .film: false
        default: nil
        }
    }

    private static func canAsk(_ account: String?) -> Bool {
        Defaults[.isLoggedIn] && SiteAccount.isCurrent(account) && SiteAddress.isConfigured && !Connectivity.shared.isOffline
    }
}
