import ComposableArchitecture
import Defaults
import Dependencies
import SwiftUI

/// The choice both the watch and the download sheets ask for: voice-over, season and episode, quality and, for a
/// download, subtitles. Each menu ticks what's chosen; premium and sign-in choices say what they need.
struct MovieSelectionFields: View {
    @Bindable var store: StoreOf<MovieSelectionFeature>
    /// The chosen quality's links can be shared (the watch sheet).
    var sharesLinks = false
    /// Subtitles are chosen here too (the download sheet; the player has its own).
    var choosesSubtitles = false
    /// A choice needs an account: the sheet asks to sign in.
    @Binding var isLoginPresented: Bool

    private var movie: MovieVideo? { store.movie }

    /// The voice-overs, unless the only one has no name: then there's nothing to choose.
    private var actings: [MovieVoiceActing] {
        let all = store.details?.voiceActing ?? []
        return all.contains { !$0.name.isEmpty } ? all : []
    }

    @Environment(\.dismiss) private var dismiss

    @Dependency(\.appRouter) private var appRouter

    @Default(.isUserPremium) private var isUserPremium
    @Default(.isLoggedIn) private var isLoggedIn

    @State private var showRating: Bool = false

    var body: some View {
        if let details = store.details {
            let isSeries = details.series != nil
            VStack(spacing: 18) {
                if isSeries || !actings.isEmpty {
                    VStack(spacing: 2.5) {
                        if !actings.isEmpty {
                            acting(rating: details.voiceActingRating ?? [])
                        }

                        if isSeries, store.selectedActing != nil {
                            if !actings.isEmpty {
                                Divider()
                            }

                            picker("key.season", choose: "key.season.select", from: store.seasons ?? [], selection: $store.selectedSeason, name: Self.seasonName)

                            Divider()

                            picker("key.episode", choose: "key.episode.select", from: store.selectedSeason?.episodes ?? [], selection: $store.selectedEpisode, name: Self.episodeName)
                        }
                    }
                    .padding(.horizontal, 15)
                    .padding(.vertical, 5)
                    .kpField()
                }

                if isSeries ? store.selectedEpisode != nil : store.selectedActing != nil {
                    quality
                }

                if choosesSubtitles, let movie, !movie.subtitles.isEmpty {
                    subtitles(movie.subtitles)
                }
            }
        } else {
            ProgressView()
        }
    }

    // MARK: - The voice-over

    private func acting(rating: [MovieVoiceActingRating]) -> some View {
        HStack {
            Text("key.acting")

            if !rating.isEmpty {
                Button {
                    showRating = true
                } label: {
                    Image(systemName: "questionmark.circle")
                        .foregroundStyle(KP.sun)
                        .font(KP.font(13, .medium))
                }
                .buttonStyle(.plain)
                .popover(isPresented: $showRating, arrowEdge: .trailing) {
                    ratings(rating.sorted { $0.percent > $1.percent })
                }
            }

            Spacer()

            Menu {
                let premium = actings.filter(\.isPremium)
                if !premium.isEmpty {
                    Section("key.premium") {
                        ForEach(premium) { acting in
                            Choice(isSelected: acting == store.selectedActing) {
                                choose(needsPremium: true) { store.selectedActing = acting }
                            } label: {
                                Label(acting.name, systemImage: "crown.fill")
                            }
                        }
                    }

                    Divider()
                }

                ForEach(actings.filter { !$0.isPremium }) { acting in
                    Choice(isSelected: acting == store.selectedActing) {
                        choose { store.selectedActing = acting }
                    } label: {
                        Text(acting.name)
                    }
                }
            } label: {
                chosen(store.selectedActing?.name, or: "key.acting.select")
            }
            .selectionMenu(hasChoice: actings.count > 1)
        }
        .padding(.vertical, 10)
    }

    private func ratings(_ rating: [MovieVoiceActingRating]) -> some View {
        ScrollView(.vertical) {
            LazyVStack(alignment: .leading, spacing: 5) {
                ForEach(rating) { rate in
                    ProgressView(value: rate.percent / 100.0) {
                        Text(rate.name)
                    } currentValueLabel: {
                        Text(verbatim: "\(rate.percent)%")
                    }
                }
            }
            .padding(15)
            .progressViewStyle(.linear)
        }
        .scrollIndicators(.visible, axes: .vertical)
        .frame(width: 300)
        .frame(maxHeight: 300)
    }

    // MARK: - The season and the episode

    /// A pop-up, not a menu: it opens on the chosen one (a season may have hundreds of episodes).
    private func picker<Value: Identifiable & Hashable>(
        _ title: LocalizedStringKey,
        choose: LocalizedStringKey,
        from values: [Value],
        selection: Binding<Value?>,
        name: @escaping (Value) -> String
    ) -> some View {
        HStack {
            Text(title)

            Spacer()

            Picker(title, selection: selection.animation(.easeInOut)) {
                if selection.wrappedValue == nil {
                    Text(choose).tag(Value?.none)
                }
                ForEach(values) { value in
                    Text(name(value)).tag(Optional(value))
                }
            }
            .pickerStyle(.menu)
            .labelsHidden()
            .buttonStyle(.borderless)
            .fixedSize()
            .disabled(values.isEmpty)
        }
        .padding(.vertical, 10)
        .waiting(values.isEmpty)
    }

    /// «Сезон 2», or the site's own name for it.
    private static func seasonName(_ season: MovieSeason) -> String {
        if season.name.isEmpty { return String(localized: "key.season-\(1)") }
        return season.name.contains(/^\d/) ? String(localized: "key.season-\(season.name)") : season.name
    }

    /// «Серия 816», or the site's own name for it.
    private static func episodeName(_ episode: MovieEpisode) -> String {
        if episode.name.isEmpty { return String(localized: "key.episode-\(1)") }
        return episode.name.contains(/^\d/) ? String(localized: "key.episode-\(episode.name)") : episode.name
    }

    // MARK: - The quality

    private var quality: some View {
        HStack {
            Text("key.quality")

            if sharesLinks, let selected = store.selectedQuality, let links = movie?.getClosestTo(quality: selected) {
                ForEach(links, id: \.self) { ShareIcon(url: $0) }
            }

            Spacer()

            Menu {
                qualities(movie?.getAccountQualities(), "key.sign_in.access", needsAccount: true)
                qualities(movie?.getPremiumQualities(), "key.premium", needsPremium: true)
                qualities(movie?.getLockedQualities(), "key.locked", needsAccount: true, needsPremium: true)
                qualities(movie?.getAvailableQualities())
            } label: {
                chosen(store.selectedQuality, or: "key.quality.select")
            }
            .selectionMenu(hasChoice: (movie?.videos.count ?? 0) > 1)
            .disabled(hasNoQuality)
        }
        .padding(15)
        .kpField()
        .waiting(hasNoQuality)
    }

    private var hasNoQuality: Bool { movie?.getAvailableQualities().isEmpty != false }

    /// The qualities that need the same of you, under their own title; the open ones have none and go last.
    @ViewBuilder
    private func qualities(_ values: [String]?, _ title: LocalizedStringKey? = nil, needsAccount: Bool = false, needsPremium: Bool = false) -> some View {
        let choices = ForEach(values ?? [], id: \.self) { quality in
            Choice(isSelected: quality == store.selectedQuality) {
                choose(needsAccount: needsAccount, needsPremium: needsPremium) { store.selectedQuality = quality }
            } label: {
                Text(quality)
            }
        }

        if let title {
            if values?.isEmpty == false {
                Section(title) { choices }

                Divider()
            }
        } else {
            choices
        }
    }

    // MARK: - The subtitles

    private func subtitles(_ all: [MovieSubtitles]) -> some View {
        HStack {
            Text("key.subtitles")

            if let selected = store.selectedSubtitles, all.contains(selected), let url = URL(string: selected.link) {
                ShareIcon(url: url)
            }

            Spacer()

            Menu {
                Choice(isSelected: store.selectedSubtitles == nil) {
                    choose { store.selectedSubtitles = nil }
                } label: {
                    Text("key.none")
                }

                ForEach(all) { subtitles in
                    Choice(isSelected: subtitles == store.selectedSubtitles) {
                        choose { store.selectedSubtitles = subtitles }
                    } label: {
                        Text(subtitles.name)
                    }
                }
            } label: {
                chosen(store.selectedSubtitles?.name, or: "key.subtitles.select")
            }
            .selectionMenu(hasChoice: true)
        }
        .padding(15)
        .kpField()
    }

    // MARK: - What the menus share

    /// Takes the choice, or asks for what it needs first: an account, then premium.
    private func choose(needsAccount: Bool = false, needsPremium: Bool = false, _ take: () -> Void) {
        if needsAccount, !isLoggedIn {
            isLoginPresented = true
        } else if needsPremium, isUserPremium == nil {
            dismiss()
            appRouter.present(.premium)
        } else {
            withAnimation(.easeInOut, take)
        }
    }

    /// A menu's own label: what's chosen, or what to choose.
    private func chosen(_ name: String?, or prompt: LocalizedStringKey) -> some View {
        Label {
            if let name {
                if name.isEmpty { Text("key.default") } else { Text(name) }
            } else {
                Text(prompt)
            }
        } icon: {
            Image(systemName: "chevron.up.chevron.down")
        }
    }

    /// A line of a menu, ticked when it's the chosen one.
    private struct Choice<Title: View>: View {
        let isSelected: Bool
        let choose: () -> Void
        @ViewBuilder let label: () -> Title

        var body: some View {
            Toggle(isOn: Binding(get: { isSelected }, set: { _ in if !isSelected { choose() } }), label: label)
        }
    }

    private struct ShareIcon: View {
        let url: URL

        var body: some View {
            ShareLink(item: url) {
                Image(systemName: "square.and.arrow.up")
                    .foregroundStyle(.secondary)
                    .font(KP.font(13, .medium))
            }
            .buttonStyle(.plain)
        }
    }
}

private extension View {
    /// Plain text with arrows at its right, while there is something to choose from.
    func selectionMenu(hasChoice: Bool) -> some View {
        menuStyle(.button)
            .menuIndicator(.hidden)
            .buttonStyle(.plain)
            .labelStyle(TitleThenIcon(showsIcon: hasChoice))
    }

    func waiting(_ isWaiting: Bool) -> some View {
        overlay {
            if isWaiting {
                ProgressView().scaleEffect(0.6)
            }
        }
    }
}

private struct TitleThenIcon: LabelStyle {
    let showsIcon: Bool

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .center, spacing: 8) {
            configuration.title

            if showsIcon {
                configuration.icon
            }
        }
    }
}
