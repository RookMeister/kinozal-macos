import SwiftUI

/// Another download app on this Mac that a video can be handed to.
enum ExternalDownloader: CaseIterable, Identifiable {
    case folx, motrix

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .folx: "key.download.folx"
        case .motrix: "key.download.motrix"
        }
    }

    private var url: URL {
        switch self {
        case .folx: URL(string: "openinfolx3://downloadAllWithFolx")!
        case .motrix: URL(string: "motrix://new-task")!
        }
    }

    var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(toOpen: url) != nil
    }

    func link(for links: [String]) -> URL {
        switch self {
        case .folx:
            url.appending(queryItems: [
                .init(name: "urls", value: links.joined(separator: "||")),
                .init(name: "urlsCount", value: "\(links.count)"),
            ])
        case .motrix:
            url.appending(queryItems: [.init(name: links.count == 1 ? "uri" : "uris", value: links.joined(separator: "\n"))])
        }
    }
}
