import Defaults
import Dependencies
import SwiftUI

/// A person's round picture; with none (or the site's stock silhouette), their initial on a colour of their own.
struct KPAvatar: View {
    let url: String
    let name: String
    var size: CGFloat = 34

    private var hasPhoto: Bool {
        !url.isEmpty && !url.contains("noavatar") && !url.contains("nopersonphoto")
    }

    private var initial: String {
        name.first(where: { $0.isLetter || $0.isNumber }).map { String($0).uppercased() } ?? "?"
    }

    private static let palette: [(Color, Color)] = [
        (Color(red: 1, green: 0.62, blue: 0.2), Color(red: 0.93, green: 0.33, blue: 0.1)),
        (Color(red: 0.36, green: 0.62, blue: 1), Color(red: 0.2, green: 0.36, blue: 0.9)),
        (Color(red: 0.3, green: 0.82, blue: 0.6), Color(red: 0.1, green: 0.55, blue: 0.45)),
        (Color(red: 0.78, green: 0.5, blue: 1), Color(red: 0.5, green: 0.28, blue: 0.85)),
        (Color(red: 1, green: 0.45, blue: 0.55), Color(red: 0.82, green: 0.2, blue: 0.38)),
        (Color(red: 0.95, green: 0.8, blue: 0.3), Color(red: 0.8, green: 0.55, blue: 0.1)),
    ]

    private var colors: (Color, Color) {
        // A stable pick per name (String.hashValue changes between launches).
        let sum = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xFFFF }
        return Self.palette[sum % Self.palette.count]
    }

    var body: some View {
        Group {
            if hasPhoto {
                KPRemoteImage(url: url, downsample: CGSize(width: size * 2, height: size * 2))
            } else {
                ZStack {
                    LinearGradient(colors: [colors.0, colors.1], startPoint: .topLeading, endPoint: .bottomTrailing)
                    Text(verbatim: initial)
                        .font(KP.font(size * 0.44, .heavy))
                        .foregroundStyle(.white)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
    }
}
