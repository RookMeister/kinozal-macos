import SwiftUI

/// A person: a round photo (their initials when there's none) and the name; opens their page.
struct PersonCircle: View {
    let person: PersonSimple
    @State private var hover = false
    @Environment(\.kpMetrics) private var metrics

    private var hasPhoto: Bool {
        !person.photo.isEmpty && person.photo != "null" && !person.photo.contains("nopersonphoto")
    }

    /// «АП» for Анна Петрова.
    private var initials: String {
        person.name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined().uppercased()
    }

    var body: some View {
        KPRouteLink(route: .person(person)) {
            VStack(spacing: 8) {
                ZStack {
                    KP.surface
                    if hasPhoto {
                        KPRemoteImage(url: person.photo, downsample: CGSize(width: 192, height: 192))
                    } else if !initials.isEmpty {
                        Text(verbatim: initials)
                            .font(KP.font(metrics.personPhoto * 0.3, .bold))
                            .foregroundStyle(KP.fg38)
                    } else {
                        Image(systemName: "person.fill")
                            .font(.system(size: 30))
                            .foregroundStyle(KP.fg38)
                    }
                }
                .frame(width: metrics.personPhoto, height: metrics.personPhoto)
                .clipShape(Circle())
                .overlay(Circle().strokeBorder(KP.fg, lineWidth: 3).padding(-5).opacity(hover ? 1 : 0))

                Text(verbatim: person.name)
                    .font(KP.font(metrics.compact ? 12 : 12.5, .medium))
                    .foregroundStyle(hover ? KP.fg : KP.fg70)
                    .multilineTextAlignment(.center)
                    // Two lines always: the row, first laid out off screen, would otherwise cut the name to one.
                    .lineLimit(2, reservesSpace: true)
                    .frame(width: metrics.personColumn)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .kpHover($hover)
        .animation(.snappy(duration: 0.18), value: hover)
    }
}

/// A label on the left, what it is on the right.
struct FactRow<Value: View>: View {
    let label: String
    @ViewBuilder var value: () -> Value

    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(verbatim: label)
                .font(KP.font(13, .medium))
                .foregroundStyle(KP.fg38)
                .frame(width: 108, alignment: .leading)
            value()
                .font(KP.font(metrics.facts, .medium))
                .foregroundStyle(KP.fg80)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Countries, genres, people, lists, collections: small capsules that open their lists.
struct ChipLinks<T: Named>: View {
    let items: [T]

    var body: some View {
        FlowLayout(spacing: 6) {
            ForEach(items) { item in
                ChipLink(item: item)
            }
        }
    }
}

struct ChipLink<T: Named>: View {
    let item: T
    @State private var hover = false

    private var title: String {
        if let list = item as? MovieList, let position = list.moviePosition {
            return "\(list.name) · \(position) место"
        }
        return item.name
    }

    var body: some View {
        KPRouteLink(route: .fromNamed(item)) {
            Text(verbatim: title)
                .font(KP.font(12.5, .medium))
                .foregroundStyle(hover ? KP.fg : KP.fg80)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(hover ? KP.chipStrong : KP.chip))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .kpHover($hover)
    }
}

/// IMDb / КиноПоиск / World Art: the number in its colour, the votes on hover; opens the source.
struct RatingLink: View {
    let source: String
    let rating: MovieRating

    @Environment(\.kpMetrics) private var metrics

    var body: some View {
        Link(destination: URL(string: rating.link) ?? URL(string: "about:blank")!) {
            HStack(spacing: 6) {
                Text(verbatim: source).foregroundStyle(KP.fg55)
                Text(verbatim: KP.ratingText(rating.value)).foregroundStyle(KP.ratingColor(rating.value).mix(with: .white, by: 0.25))
            }
            .font(KP.font(metrics.compact ? 12.5 : 13, .semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .background(Capsule().fill(KP.chip))
        }
        .buttonStyle(.plain)
        .help("Голосов: \(rating.votesCount)")
    }
}

/// The site's ten stars: filled to its rating; under the pointer, the one you'd give (once, when signed in).
struct SiteRating: View {
    let rating: Float
    let rated: Bool
    let votes: String?
    let canRate: Bool
    let rate: (Int) -> Void

    @State private var hover: Int?

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 2) {
                ForEach(1 ... 10, id: \.self) { star in
                    let lit = hover.map { star <= $0 } ?? (Float(star) <= rating.rounded())
                    Image(systemName: "star.fill")
                        .font(.system(size: 13))
                        .foregroundStyle(lit ? (hover != nil ? KP.sun : KP.fg80) : KP.fg.opacity(0.18))
                        .onHover { inside in
                            guard canRate, !rated else { return }
                            hover = inside ? star : (hover == star ? nil : hover)
                        }
                        .onTapGesture {
                            guard canRate, !rated else { return }
                            rate(star)
                        }
                }
            }
            Text(verbatim: hover.map { "\($0)" } ?? KP.ratingText(rating))
                .font(KP.font(14, .semibold).monospacedDigit())
                .foregroundStyle(KP.fg)
                .contentTransition(.numericText())
            if let votes, hover == nil {
                Text(verbatim: "(\(votes))")
                    .font(KP.font(12.5))
                    .foregroundStyle(KP.fg38)
            }
            if rated {
                Text(verbatim: "вы оценили")
                    .font(KP.font(12.5))
                    .foregroundStyle(KP.fg38)
            }
        }
        .animation(.snappy(duration: 0.12), value: hover)
    }
}
