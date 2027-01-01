import SwiftUI

struct Comment: Identifiable, Hashable, Sendable {
    let commentId: String
    let date: String
    let author: String
    let photo: String
    let text: AttributedString
    /// Looked for once: the text's runs are gone through for it.
    let hasSpoilers: Bool
    private(set) var replies: [Comment]
    private(set) var likesCount: Int
    private(set) var isLiked: Bool
    let selfComment: Bool
    let id: UUID

    init(commentId: String, date: String, author: String, photo: String, text: AttributedString, replies: [Comment], likesCount: Int, isLiked: Bool, selfComment: Bool, id: UUID = .init()) {
        self.commentId = commentId
        self.date = date
        self.author = author
        self.photo = photo
        self.text = text
        hasSpoilers = text.runs[SpoilerKey.self].contains { $0.0 != nil }
        self.replies = replies
        self.likesCount = likesCount
        self.isLiked = isLiked
        self.selfComment = selfComment
        self.id = id
    }

    static func == (lhs: Comment, rhs: Comment) -> Bool {
        lhs.id == rhs.id
            && lhs.likesCount == rhs.likesCount
            && lhs.isLiked == rhs.isLiked
            && lhs.replies == rhs.replies
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    mutating func like(_ count: Int, _ isLiked: Bool, _ comment: Comment) {
        if id == comment.id {
            likesCount = count
            self.isLiked = isLiked
        } else {
            for index in replies.indices {
                replies[index].like(count, isLiked, comment)
            }
        }
    }

    func findComment(_ commentId: String) -> Comment? {
        if self.commentId == commentId {
            return self
        } else {
            for reply in replies {
                if let comment = reply.findComment(commentId) {
                    return comment
                }
            }
        }

        return nil
    }
}

extension Comment {
    enum SpoilerKey: AttributedStringKey {
        typealias Value = UUID

        static let name = "com.kinozal.spoiler"
    }
}
