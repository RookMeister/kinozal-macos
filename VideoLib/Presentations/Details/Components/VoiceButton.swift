import ComposableArchitecture
import Defaults
import SwiftUI

/// Beside «Смотреть»: the chosen voice-over, and a window with the others. Nothing where there's no choice.
struct VoiceButton: View {
    @Bindable var store: StoreOf<MovieSelectionFeature>
    /// Without it only the icon and the arrow: the name doesn't fit.
    var showsName = true

    @State private var isOpen = false

    var body: some View {
        if let details = store.details, let actings = details.voiceActing, actings.count > 1, let selected = store.selectedActing {
            Button {
                isOpen.toggle()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "waveform")
                    if showsName {
                        Text(verbatim: selected.name)
                            .truncationMode(.tail)
                            .frame(maxWidth: 150)
                    }
                    Image(systemName: "chevron.down")
                        .font(.system(size: 11, weight: .bold))
                        .padding(.leading, 4)
                }
            }
            .buttonStyle(KPSecondaryButtonStyle())
            .kpHint("Озвучка: \(selected.name)")
            .accessibilityLabel(Text(verbatim: "Озвучка: \(selected.name)"))
            .popover(isPresented: $isOpen, arrowEdge: .bottom) {
                VoiceList(store: store, actings: actings, popularity: details.voiceActingRating ?? []) { acting in
                    isOpen = false
                    if acting != store.selectedActing { store.selectedActing = acting }
                }
            }
            .onChange(of: isOpen) { _, open in
                store.send(open ? .voicesOpened : .voicesClosed)
            }
        }
    }
}

/// The voice-overs, each with its seasons: those with the season you're on, then those without it.
private struct VoiceList: View {
    let store: StoreOf<MovieSelectionFeature>
    let actings: [MovieVoiceActing]
    /// The site's «рейтинг озвучек»: each one's share of the viewers.
    let popularity: [MovieVoiceActingRating]
    let choose: (MovieVoiceActing) -> Void

    @Default(.isUserPremium) private var isUserPremium

    private struct Group: Identifiable {
        let title: String?
        let actings: [MovieVoiceActing]
        var id: String { title ?? "" }
    }

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 0) {
                let groups = groups
                ForEach(groups) { group in
                    if group.id != groups.first?.id {
                        Divider().padding(.horizontal, 10).padding(.vertical, 6)
                    }
                    if let title = group.title { header(title) }
                    ForEach(group.actings) { acting in
                        VoiceRow(
                            name: acting.name,
                            seasons: store.voiceSeasons[acting.translatorId]?.text,
                            detail: detail(for: acting),
                            selected: acting == store.selectedActing,
                            dimmed: acting.isPremium && isUserPremium == nil
                        ) {
                            choose(acting)
                        }
                    }
                }
            }
            .padding(8)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(minWidth: 300, maxHeight: 460)
        .fixedSize(horizontal: true, vertical: true)
    }

    /// One list until every voice-over is known, so that the rows move at most once under the pointer.
    private var groups: [Group] {
        guard let season = store.selectedSeason else { return [Group(title: nil, actings: actings)] }
        let known = store.voiceSeasons
        let unknown = actings.filter { known[$0.translatorId] == nil }
        guard unknown.isEmpty || !store.isReadingVoices else {
            return [Group(title: "Узнаём сезоны…", actings: actings)]
        }
        let isNumber = season.name.first?.isNumber == true
        return [
            Group(title: isNumber ? "Есть сезон \(season.name)" : "Есть «\(season.name)»", actings: actings.filter { known[$0.translatorId]?.has(season.seasonId) == true }),
            Group(title: isNumber ? "Нет сезона \(season.name)" : "Нет «\(season.name)»", actings: actings.filter { known[$0.translatorId]?.has(season.seasonId) == false }),
            Group(title: "Сезоны неизвестны", actings: unknown),
        ].filter { !$0.actings.isEmpty }
    }

    private func header(_ title: String) -> some View {
        Text(verbatim: title)
            .font(KP.font(12, .semibold))
            .foregroundStyle(KP.fg55)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .accessibilityAddTraits(.isHeader)
    }

    /// «42%», and what the site marks on it: «с рекламой», «CAMRip», «реж. версия», «Premium» (without premium).
    private func detail(for acting: MovieVoiceActing) -> String? {
        var parts: [String] = []
        if let percent = popularity.first(where: { $0.name == acting.name })?.percent {
            parts.append(percent < 1 ? "<1%" : "\(Int(percent.rounded()))%")
        }
        if acting.isAds == "1" { parts.append("с рекламой") }
        if acting.isCamrip == "1" { parts.append("CAMRip") }
        if acting.isDirector == "1" { parts.append("реж. версия") }
        if acting.isPremium, isUserPremium == nil { parts.append("Premium") }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
}

/// «✓ Animedia · сезоны 1–22      79%».
private struct VoiceRow: View {
    let name: String
    let seasons: String?
    let detail: String?
    let selected: Bool
    let dimmed: Bool
    let action: () -> Void

    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .bold))
                    .opacity(selected ? 1 : 0)
                Text(verbatim: [name, seasons].compactMap { $0 }.joined(separator: " · "))
                    .font(KP.font(13.5, selected ? .semibold : .medium))
                Spacer(minLength: 24)
                if let detail {
                    Text(verbatim: detail)
                        .font(KP.font(12, .medium).monospacedDigit())
                        .foregroundStyle(KP.fg55)
                }
            }
            .lineLimit(1)
            .foregroundStyle(dimmed ? KP.fg38 : KP.fg)
            .padding(.horizontal, 10)
            .frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hover ? KP.chip : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .kpHover($hover)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
