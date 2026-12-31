import ComposableArchitecture
import Defaults
import SwiftUI

/// A title's page: the banner (its large poster, name, facts, what to do), then what it's about and the facts with
/// links, the voice-overs and episodes, the directors and the cast, the franchise, the release schedule, similar
/// titles and the reviews.
/// Until the page is in (details nil) it is already laid out: the card's name and picture in the banner, grey
/// stand-ins for the rest, which the real content then takes over in place.
struct DetailsComponentView: View {
    private let details: MovieDetailed?
    private let previewTitle: String
    private let previewPoster: String?

    init(details: MovieDetailed?, previewTitle: String, previewPoster: String?) {
        self.details = details
        self.previewTitle = previewTitle
        self.previewPoster = previewPoster
    }

    @Environment(StoreOf<DetailsFeature>.self) private var store
    @Environment(Downloader.self) private var downloader
    @Environment(\.openWindow) private var openWindow
    @Environment(\.dismissWindow) private var dismissWindow

    @Environment(\.kpMetrics) private var metrics
    @Environment(\.controlActiveState) private var controlActiveState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Default(.isLoggedIn) private var isLoggedIn

    /// «Смотреть» or an episode was pressed before its stream was in: play once it is.
    @State private var pendingPlay = false
    /// …and it was «С начала».
    @State private var pendingStartOver = false
    /// The banner's buttons, all at once; they stay from then on.
    @State private var showsActions = false
    /// The trailer playing in the banner (see BannerTrailer).
    @State private var bannerTrailer: BannerTrailer?
    /// The banner has no room for every button's name: «С начала» and «Трейлер» are icons then.
    @State private var isNarrow = false
    /// Where the banner is in the window: the trailer's own window opens from there.
    /// (A box: it changes with every step of a scroll, and nothing on the page is drawn from it.)
    @State private var bannerFrame = FrameBox()
    @Default(.bannerTrailers) private var bannerTrailers
    @Default(.releaseReminders) private var reminders

    var body: some View {
        @Bindable var store = store

        VStack(alignment: .leading, spacing: metrics.sectionGap) {
            KPHero(
                kicker: kindTitle,
                title: details?.nameRussian ?? previewTitle,
                original: details?.nameOriginal,
                facts: details.map(heroFacts) ?? [],
                ratings: details?.heroRatings ?? [],
                descriptionLines: 0,
                details: true,
                isPlaceholder: details == nil,
                entrance: true,
                titleSizeBasis: previewTitle.isEmpty ? nil : previewTitle,
                video: bannerTrailer.map { trailer in
                    AnyView(
                        BannerTrailerVideo(player: trailer.player)
                            // Not 0: WebKit stops a video nobody could see.
                            .opacity(trailer.isShowing && bannerTrailers ? 1 : 0.01)
                    )
                }
            ) {
                // The card's picture (decoded at the card's size, so straight from memory, in the first frame) stays
                // underneath; the large one fades in over it, so the picture only sharpens, never dims.
                ZStack {
                    if let poster = previewPoster ?? details?.poster {
                        KPRemoteImage(url: poster, downsample: previewPoster == nil ? nil : KP.cardPosterPixels(), immediate: true)
                    }
                    // The full-size picture over it: the large poster, or the page's own one when there's none (left out
                    // when it is the very picture already underneath).
                    if let details {
                        let large = details.hposter.isEmpty ? details.poster : details.hposter
                        if !large.isEmpty, previewPoster != nil || large != details.poster {
                            KPRemoteImage(url: large, clearPlaceholder: true)
                                .transition(.identity)
                        }
                    }
                }
            } actions: {
                // One slot: the stand-ins and the buttons overlap while they cross-fade, instead of standing side by
                // side in the row for a moment.
                ZStack(alignment: .leading) {
                    if let details, showsActions {
                        HStack(spacing: 12) { actions(details) }
                            .animation(.smooth(duration: 0.3), value: store.selection?.resumePosition != nil)
                            .animation(.smooth(duration: 0.3), value: store.isBookmarked)
                            .transition(.opacity)
                    } else {
                        HStack(spacing: 12) { DetailsActionsPlaceholder() }
                            .transition(.opacity)
                    }
                }
            }

            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { [bannerFrame] in bannerFrame.rect = $0 }
            .onGeometryChange(for: Bool.self) { $0.size.width < Self.roomyBanner } action: { isNarrow = $0 }
            .onScrollVisibilityChange(threshold: 0.35) { visible in
                bannerTrailer?.hold("scroll", !visible)
            }
            .toolbar {
                // In the window's bar, as Apple TV's: one glass capsule with the sound and full screen, fixed at the top.
                if let trailer = bannerTrailer, trailer.isShowing, bannerTrailers {
                    // Pushed to the bar's right edge, as Apple TV's.
                    if #available(macOS 26.0, *) {
                        ToolbarSpacer(.flexible)
                    }
                    ToolbarItemGroup(placement: .automatic) {
                        trailerControls(trailer)
                    }
                }
            }

            ZStack(alignment: .topLeading) {
                if let details {
                    DetailsSections(details: details, store: store, play: playEpisode)
                        .equatable()
                        .transition(.opacity.combined(with: .offset(y: 24)))
                } else {
                    DetailsSectionsPlaceholder()
                        .transition(.opacity)
                }
            }
        }
        .padding(.bottom, metrics.screenBottom)
        .onChange(of: store.actionsReady, initial: true) { _, ready in
            if ready { withAnimation(.smooth(duration: 0.35)) { showsActions = true } }
        }
        .task(id: details == nil) {
            // Something doesn't answer: the rest isn't kept waiting for it.
            guard details != nil, !showsActions else { return }
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { withAnimation(.smooth(duration: 0.35)) { showsActions = true } }
        }
        .onAppear {
            // Back on the page (from a person's page, say): where things were left may have moved.
            refreshPositions()
        }
        .onChange(of: controlActiveState) { _, state in
            // The window is in front again, the player closed: «Продолжить с …» and the ticks catch up.
            if state == .key { refreshPositions() }
            // The banner's trailer holds while the window is behind (a sheet, the player, another app).
            bannerTrailer?.hold("window", state != .key)
        }
        // The player's last report may come just after that.
        .modifier(PlayedHere(id: store.selection?.id.id) {
            if controlActiveState == .key { refreshPositions() }
        })
        .onChange(of: store.trailer, initial: true) { _, id in
            guard bannerTrailer == nil, let id, bannerTrailers else { return }
            let trailer = BannerTrailer(id: id)
            trailer.hold("window", controlActiveState != .key)
            bannerTrailer = trailer
            trailer.begin()
        }
        .onChange(of: bannerTrailers) { _, on in
            bannerTrailer?.hold("setting", !on)
        }
        .onAppear { bannerTrailer?.hold("page", false) }
        .onDisappear { bannerTrailer?.hold("page", true) }
        .onChange(of: readiness, initial: true) {
            guard pendingPlay || store.autoWatch else { return }
            if let data = store.selection?.playerData(startOver: pendingStartOver) {
                openPlayer(data)
            } else if store.selection?.movie?.needPremium == true {
                // Premium-only: the sheet explains it and offers premium.
                pendingPlay = false
                pendingStartOver = false
                if store.autoWatch { store.send(.autoWatchHandled) }
                store.send(.watchTapped)
            } else {
                chooseQualityIfNeeded()
            }
        }
        .sheet(item: $store.scope(state: \.destination?.watch, action: \.destination.watch)) { store in
            WatchSheetView(store: store)
        }
        .sheet(item: $store.scope(state: \.destination?.download, action: \.destination.download)) { store in
            DownloadSheetView(store: store)
        }
    }

    /// The banner trailer's buttons (in the window's bar): sound on or off, and full screen.
    @ViewBuilder
    private func trailerControls(_ trailer: BannerTrailer) -> some View {
        Button {
            trailer.toggleMute()
        } label: {
            Image(systemName: trailer.isMuted ? "speaker.slash" : "speaker.wave.2")
                .contentTransition(.symbolEffect(.replace))
        }
        .help(trailer.isMuted ? "Включить звук" : "Выключить звук")
        .accessibilityLabel(trailer.isMuted ? "Включить звук" : "Выключить звук")

        Button {
            expandTrailer(trailer)
        } label: {
            Image(systemName: "arrow.up.left.and.arrow.down.right")
        }
        .help("Трейлер на весь экран")
        .accessibilityLabel("Трейлер на весь экран")
    }

    /// The banner's trailer out of the banner into full screen, from the banner's place on screen.
    private func expandTrailer(_ trailer: BannerTrailer) {
        trailer.expand(from: bannerFrame.rect, in: NSApp.keyWindow, title: details?.nameRussian ?? previewTitle)
    }

    /// «Фильм · 18+», «Аниме · сериал · 16+»: what it is from the site's section in the title's address, known from
    /// the first frame (so the line is there at once), then whether it has episodes and the age once the page is in.
    private var kindTitle: String? {
        let section = store.id.pathParts.first ?? ""
        let isSeries = details.map { $0.series != nil }
        let kind: String? = switch section {
        case "films": "Фильм"
        case "series": "Сериал"
        case "cartoons": isSeries == true ? "Мультфильм · сериал" : "Мультфильм"
        case "animation": isSeries == true ? "Аниме · сериал" : "Аниме"
        case "show": isSeries == true ? "ТВ-шоу · сериал" : "ТВ-шоу"
        default: isSeries.map { $0 ? "Сериал" : "Фильм" }
        }
        let parts = [kind, details?.ageRestriction].compactMap { $0 }.filter { !$0.isEmpty }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// «2024 · США, Великобритания · 2 ч 4 мин · Драма, Триллер». The age is in the kicker.
    private func heroFacts(_ details: MovieDetailed) -> [String] {
        var facts: [String] = []
        if let year = details.displayYear { facts.append(year) }
        if let countries = details.countries, !countries.isEmpty { facts.append(countries.prefix(2).map(\.name).joined(separator: ", ")) }
        if let duration = details.duration, duration > 0 {
            facts.append(duration >= 60 ? "\(duration / 60) ч \(duration % 60) мин" : "\(duration) мин")
        }
        if let genres = details.genres, !genres.isEmpty { facts.append(genres.prefix(2).map(\.name).joined(separator: ", ")) }
        return facts
    }

    // MARK: - Playing

    /// Changes whenever what «Смотреть» would start becomes ready or changes.
    private var readiness: String {
        guard let selection = store.selection else { return "" }
        return [selection.selectedActing?.translatorId, selection.selectedEpisode?.episodeId, selection.selectedQuality, selection.movie == nil ? nil : "video"]
            .map { $0 ?? "-" }
            .joined(separator: "|")
    }

    /// `startOver`: «С начала», from 0 rather than where it was left.
    private func play(startOver: Bool = false) {
        guard let selection = store.selection else {
            store.send(.watchTapped)
            return
        }
        if let data = selection.playerData(startOver: startOver) {
            openPlayer(data)
        } else if selection.movie?.needPremium == true {
            store.send(.watchTapped)
        } else {
            pendingPlay = true
            pendingStartOver = startOver
            chooseQualityIfNeeded()
        }
    }

    private func playEpisode(_ episode: MovieEpisode?) {
        guard let episode, episode != store.selection?.selectedEpisode else {
            play()
            return
        }
        pendingPlay = true
        pendingStartOver = false
        store.send(.selection(.binding(.set(\.selectedEpisode, episode))))
    }

    /// With «ask every time» as the default quality the stream has none chosen: the best one, rather than waiting.
    private func chooseQualityIfNeeded() {
        guard let selection = store.selection, selection.selectedQuality == nil,
              let best = selection.movie?.getAvailableQualities().last else { return }
        store.send(.selection(.binding(.set(\.selectedQuality, best))))
    }

    private func openPlayer(_ data: PlayerData) {
        pendingPlay = false
        pendingStartOver = false
        if store.autoWatch { store.send(.autoWatchHandled) }
        dismissWindow(id: Windows.player.id)
        openWindow(id: Windows.player.id, value: data)
    }

    private func refreshPositions() {
        guard store.selection != nil else { return }
        store.send(.selection(.refreshPositions))
    }

    /// «Смотреть · 1 сезон, 4 серия» for a series, so it's clear what starts; «Продолжить · 1 сезон, 5 серия с
    /// 12:34» («Продолжить с 1:02:34» for a film) when it was left partway.
    private var playTitle: String {
        let selection = store.selection
        let what: String? = if let season = selection?.selectedSeason, let episode = selection?.selectedEpisode {
            "\(season.name.first?.isNumber == true ? "\(season.name) сезон" : season.name), \(episode.name.first?.isNumber == true ? "\(episode.name) серия" : episode.name)"
        } else {
            nil
        }
        guard let resume = selection?.resumePosition else { return what.map { "Смотреть · \($0)" } ?? "Смотреть" }
        return what.map { "Продолжить · \($0) с \(Self.clock(resume))" } ?? "Продолжить с \(Self.clock(resume))"
    }

    /// «12:34», «1:02:34».
    private static func clock(_ seconds: Double) -> String {
        let s = Int(seconds)
        return s < 3600 ? String(format: "%d:%02d", s / 60, s % 60) : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    // MARK: - Buttons

    /// The banner's width with room for all the buttons by name.
    private static let roomyBanner: CGFloat = 1180

    @ViewBuilder
    private func actions(_ details: MovieDetailed) -> some View {
        if details.available, let next = store.selection?.nextEpisodeNote {
            // The last episode out is watched: nothing to press until the next one, its cards still play.
            inactiveAction(next.text, icon: "clock")
                .help(next.hint)
        } else if details.available {
            Button {
                play()
            } label: {
                HStack(spacing: 8) {
                    if pendingPlay, !pendingStartOver {
                        ProgressView().controlSize(.small).tint(KP.onAccent)
                    } else {
                        Image(systemName: "play.fill")
                    }
                    Text(verbatim: playTitle)
                        .truncationMode(.middle)
                        .frame(maxWidth: metrics.compact ? 300 : 340)
                }
                .contentTransition(.opacity)
            }
            .buttonStyle(KPPrimaryButtonStyle())
            .keyboardShortcut(.defaultAction)
            .animation(.snappy, value: playTitle)
        }

        // Beside «Смотреть», and beside what stands in its place: another voice-over may have the next episode.
        if details.available, let selection = store.scope(state: \.selection, action: \.selection) {
            VoiceButton(store: selection)
        }

        if details.available, store.selection?.nextEpisodeNote == nil {
            // Left partway: from 0 instead (the player then skips where it was left, once).
            if store.selection?.resumePosition != nil {
                Button {
                    play(startOver: true)
                } label: {
                    HStack(spacing: 8) {
                        ZStack {
                            Image(systemName: "arrow.counterclockwise").opacity(pendingPlay && pendingStartOver ? 0 : 1)
                            if pendingPlay, pendingStartOver {
                                ProgressView().controlSize(.mini)
                            }
                        }
                        if !isNarrow { Text(verbatim: "С начала") }
                    }
                }
                .buttonStyle(KPSecondaryButtonStyle())
                .accessibilityLabel(Text(verbatim: "С начала"))
                .help("Смотреть с самого начала")
                .transition(reduceMotion ? .opacity : .scale(scale: 0.6, anchor: .leading).combined(with: .opacity))
            }
        } else if !details.available {
            // «Выйдет 12 декабря 2026»: when, if the site says.
            let day = details.releaseDate.flatMap { $0.isEmpty ? nil : $0.replacing(#/\s*(г\.?|года)$/#, with: "") }
            let soon = day.map { "Выйдет \($0)" } ?? "Скоро на сайте"
            inactiveAction(details.comingSoon ? soon : "Пока недоступно", icon: details.comingSoon ? "clock" : "network.slash")

            if details.comingSoon {
                let reminding = reminders.contains { $0.id == store.id }
                Button {
                    store.send(.reminderTapped)
                } label: {
                    Label {
                        Text(verbatim: reminding ? "Напомним о выходе" : "Напомнить о выходе")
                    } icon: {
                        Image(systemName: reminding ? "bell.fill" : "bell")
                    }
                    .contentTransition(.opacity)
                }
                .buttonStyle(KPSecondaryButtonStyle())
                .help(reminding ? "Не напоминать" : "Пришлём уведомление, когда можно будет смотреть")
            }
        }

        if store.trailer != nil || store.trailerSearching {
            Button {
                // The banner's own trailer when there is one (from where it is, with sound), else a window of its own.
                if let bannerTrailer, bannerTrailers {
                    expandTrailer(bannerTrailer)
                } else if let id = store.trailer {
                    TrailerWindow.present(id: id, from: nil, title: details.nameRussian)
                }
            } label: {
                HStack(spacing: 8) {
                    ZStack {
                        Image(systemName: "film").opacity(store.trailer == nil ? 0 : 1)
                        if store.trailer == nil {
                            ProgressView().controlSize(.mini)
                        }
                    }
                    if !isNarrow { Text(verbatim: "Трейлер") }
                }
            }
            .buttonStyle(KPSecondaryButtonStyle())
            .accessibilityLabel(Text(verbatim: "Трейлер"))
            .disabled(store.trailer == nil)
            .opacity(store.trailer == nil ? 0.5 : 1)
            .help(store.trailer == nil ? "Ищем трейлер…" : "Трейлер")
            .transition(.scale(scale: 0.6, anchor: .leading).combined(with: .opacity))
        }

        if isLoggedIn {
            bookmarksMenu
        }

        // КиноЗал: отметить выбранную серию (или фильм) просмотренной без просмотра — здесь и на сайте.
        if details.available, let selection = store.scope(state: \.selection, action: \.selection), selection.details != nil,
           details.series == nil || selection.selectedEpisode != nil
        {
            WatchedButton(store: selection, isSeries: details.series != nil)
        }

        if details.available, downloader.isRunning {
            Button {
                store.send(.downloadTapped)
            } label: {
                Image(systemName: "arrow.down.circle")
            }
            .buttonStyle(KPIconButtonStyle())
            .help("Скачать")
            .accessibilityLabel(Text(verbatim: "Скачать"))
        }

    }

    /// In «Смотреть»'s place when there's nothing to press: a dim capsule of the same size that says why.
    private func inactiveAction(_ text: String, icon: String) -> some View {
        Label {
            Text(verbatim: text)
        } icon: {
            Image(systemName: icon)
        }
        .font(KP.font(metrics.controlFont, .semibold))
        .foregroundStyle(KP.fg55)
        .padding(.horizontal, metrics.controlPadding)
        .frame(height: metrics.control)
        .background(Capsule().fill(KP.chip))
    }

    /// «В закладки»: the folders, those it's in ticked (a press puts it in or takes it out), and a new one.
    private var bookmarksMenu: some View {
        Menu {
            if let folders = store.bookmarks {
                ForEach(folders) { folder in
                    Toggle(isOn: Binding(get: { folder.isChecked == true }, set: { _ in store.send(.bookmarkToggled(folder)) })) {
                        Text(verbatim: folder.name)
                    }
                }
            } else {
                Text(verbatim: "Папки загружаются…")
            }
            Divider()
            Button("Новая папка…") { store.send(.newFolderTapped) }
        } label: {
            HStack(spacing: 8) {
                Image(systemName: store.isBookmarked ? "bookmark.fill" : "bookmark")
                Text(verbatim: store.isBookmarked ? "В закладках" : "В закладки")
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .padding(.leading, 4)
            }
        }
        .menuStyle(.button)
        .buttonStyle(KPSecondaryButtonStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        // One control for VoiceOver, «В закладки», not its icon and arrow apart.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: store.isBookmarked ? "В закладках" : "В закладки"))
        .accessibilityAddTraits(.isButton)
    }

}

private final class FrameBox {
    var rect: CGRect = .zero
}

/// Says when the title's last viewing here changes. Reads the history itself, so the page isn't drawn again with it.
private struct PlayedHere: ViewModifier {
    let id: String?
    let action: () -> Void

    @Environment(\.kpWatchHistory) private var history

    func body(content: Content) -> some View {
        content.onChange(of: history[id]) { action() }
    }
}
