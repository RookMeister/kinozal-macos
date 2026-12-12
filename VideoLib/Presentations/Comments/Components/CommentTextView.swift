import ComposableArchitecture
import SwiftUI

struct CommentTextView: View {
    let comment: Comment
    /// The spoilers' text in its place; otherwise only a mark that there is one.
    let showsSpoilers: Bool

    @Environment(StoreOf<CommentsFeature>.self) private var store

    var body: some View {
        Text(shown)
            .lineLimit(nil)
            .multilineTextAlignment(.leading)
            .textSelection(.enabled)
            // All its lines, always: never cut to fit a height worked out before its width.
            .fixedSize(horizontal: false, vertical: true)
            .environment(\.openURL, OpenURLAction { url in
                guard let path = url.cleanPath, url.id != nil else { return .systemAction }

                if let fragment = url.cleanFragment, fragment.contains("comment") {
                    let commentId = fragment.replacingOccurrences(of: "comment", with: "")

                    store.send(.linkedCommentTapped(movieId: path, commentId: commentId))

                    return .handled
                } else {
                    store.send(.movieLinkTapped(.init(movieId: path)))

                    return .handled
                }
            })
    }

    private var shown: AttributedString {
        let text = comment.text
        guard comment.hasSpoilers else { return text }
        return text.runs[Comment.SpoilerKey.self].reduce(into: AttributedString()) { result, run in
            let (id, range) = run
            guard id != nil else {
                result += text[range]
                return
            }
            var part = showsSpoilers ? AttributedString(text[range]) : AttributedString("\u{00A0}спойлер\u{00A0}")
            part.backgroundColor = KP.chip
            if !showsSpoilers { part.foregroundColor = KP.fg55 }
            result += part
        }
    }
}
