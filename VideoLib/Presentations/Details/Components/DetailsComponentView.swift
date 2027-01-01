import ComposableArchitecture
import Defaults
import SwiftUI

/// A title's page: the poster with the name, what to do, what it's about and the facts beside it, then the episodes,
/// the cast, the franchise, the release schedule, similar titles and the reviews.
/// Until the page is in (details nil) it is already laid out: the card's name and picture at the top, grey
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
    /// The page's buttons, all at once; they stay from then on.
    @State private var showsActions = false
    @Default(.releaseReminders) private var reminders

    var body: some View {
        @Bindable var store = store

        VStack(alignment: .leading, spacing: metrics.sectionGap) {
            TitleHeader(
                kicker: kindTitle,
                details: details,
                previewTitle: previewTitle,
                previewPoster: previewPoster,
                canRate: isLoggedIn,
                rate: { store.send(.rate($0)) }
            ) {
                // One slot: the stand-ins and the buttons overlap while they cross-fade, instead of standing side by
                // side in the row for a moment.
                ZStack(alignment: .leading) {
                    if let details, showsActions {
                        // Always one row, the fullest that fits beside the poster.
                        ViewThatFits(in: .horizontal) {
                            ForEach(ActionsRow.allCases, id: \.self) { row in
                                HStack(spacing: 8) { actions(details, in: row) }
                            }
                        }
                            .animation(.smooth(duration: 0.3), value: store.selection?.resumePosition != nil)
                            .animation(.smooth(duration: 0.3), value: store.isBookmarked)
                            .transition(.opacity)
                    } else {
                        HStack(spacing: 8) { DetailsActionsPlaceholder() }
                            .transition(.opacity)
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
        }
        // The player's last report may come just after that.
        .modifier(PlayedHere(id: store.selection?.id.id) {
            if controlActiveState == .key { refreshPositions() }
        })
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

    /// «Смотреть · 1 сезон, 4 серия» for a series, so it's clear what starts; «1 сезон, 5 серия · 12:34» («Продолжить с
    /// 1:02:34» for a film) when it was left partway.
    private var playTitle: String {
        guard let resume = store.selection?.resumePosition else { return chosenEpisode.map { "Смотреть · \($0)" } ?? "Смотреть" }
        return chosenEpisode.map { "\($0) · \(Self.clock(resume))" } ?? "Продолжить с \(Self.clock(resume))"
    }

    /// The same in full, for the tooltip and VoiceOver: «Продолжить · 1 сезон, 5 серия с 12:34».
    private var playHint: String {
        guard let resume = store.selection?.resumePosition, let chosenEpisode else { return playTitle }
        return "Продолжить · \(chosenEpisode) с \(Self.clock(resume))"
    }

    /// «1 сезон, 5 серия»; nil for a film.
    private var chosenEpisode: String? {
        let selection = store.selection
        return if let season = selection?.selectedSeason, let episode = selection?.selectedEpisode {
            "\(season.name.first?.isNumber == true ? "\(season.name) сезон" : season.name), \(episode.name.first?.isNumber == true ? "\(episode.name) серия" : episode.name)"
        } else {
            nil
        }
    }

    /// «12:34», «1:02:34».
    private static func clock(_ seconds: Double) -> String {
        let s = Int(seconds)
        return s < 3600 ? String(format: "%d:%02d", s / 60, s % 60) : String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60)
    }

    // MARK: - Buttons

    /// The row's buttons by the room there is: all of them; the rare ones in «Ещё»; and the voice-over without its name.
    private enum ActionsRow: CaseIterable {
        case full, more, tight
    }

    @ViewBuilder
    private func actions(_ details: MovieDetailed, in row: ActionsRow) -> some View {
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
            .help(playHint)
            .accessibilityLabel(Text(verbatim: playHint))
            .animation(.snappy, value: playTitle)
        }

        // Beside «Смотреть», and beside what stands in its place: another voice-over may have the next episode.
        if details.available, let selection = store.scope(state: \.selection, action: \.selection) {
            VoiceButton(store: selection, showsName: row != .tight)
        }

        if details.available, store.selection?.nextEpisodeNote == nil {
            // Left partway: from 0 instead (the player then skips where it was left, once).
            if store.selection?.resumePosition != nil {
                Button {
                    play(startOver: true)
                } label: {
                    ZStack {
                        Image(systemName: "arrow.counterclockwise").opacity(pendingPlay && pendingStartOver ? 0 : 1)
                        if pendingPlay, pendingStartOver {
                            ProgressView().controlSize(.mini)
                        }
                    }
                }
                .buttonStyle(KPIconButtonStyle())
                .accessibilityLabel(Text(verbatim: "С начала"))
                .kpHint("Смотреть с самого начала")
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

        if row == .full { trailerButton(details) }

        if isLoggedIn {
            bookmarksMenu
        }

        if row == .full {
            watchedButton(details)
            downloadButton(details)
        } else if hasTrailer || canMark(details) || canDownload(details) {
            Menu {
                trailerButton(details, inMenu: true)
                watchedButton(details, inMenu: true)
                downloadButton(details, inMenu: true)
            } label: {
                Image(systemName: "ellipsis")
            }
            .menuStyle(.button)
            .buttonStyle(KPIconButtonStyle())
            .menuIndicator(.hidden)
            .fixedSize()
            .kpHint("Ещё")
            .accessibilityLabel(Text(verbatim: "Ещё"))
        }
    }

    private var hasTrailer: Bool { store.trailer != nil || store.trailerSearching }

    private func canMark(_ details: MovieDetailed) -> Bool {
        guard details.available, let selection = store.selection, selection.details != nil else { return false }
        return details.series == nil || selection.selectedEpisode != nil
    }

    private func canDownload(_ details: MovieDetailed) -> Bool { details.available && downloader.isRunning }

    @ViewBuilder
    private func trailerButton(_ details: MovieDetailed, inMenu: Bool = false) -> some View {
        if hasTrailer {
            let open: () -> Void = { if let id = store.trailer { TrailerWindow.present(id: id, title: details.nameRussian) } }
            if inMenu {
                Button(action: open) { Label("Трейлер", systemImage: "film") }
                    // macOS 27 shows a menu's icons only when asked to.
                    .labelStyle(.titleAndIcon)
                    .disabled(store.trailer == nil)
            } else {
                Button(action: open) {
                    ZStack {
                        Image(systemName: "film").opacity(store.trailer == nil ? 0 : 1)
                        if store.trailer == nil {
                            ProgressView().controlSize(.mini)
                        }
                    }
                }
                .buttonStyle(KPIconButtonStyle())
                .accessibilityLabel(Text(verbatim: "Трейлер"))
                .disabled(store.trailer == nil)
                .opacity(store.trailer == nil ? 0.5 : 1)
                .kpHint(store.trailer == nil ? "Ищем трейлер…" : "Трейлер")
                .transition(.scale(scale: 0.6, anchor: .leading).combined(with: .opacity))
            }
        }
    }

    /// КиноЗал: отметить выбранную серию (или фильм) просмотренной без просмотра — здесь и на сайте.
    @ViewBuilder
    private func watchedButton(_ details: MovieDetailed, inMenu: Bool = false) -> some View {
        if canMark(details), let selection = store.scope(state: \.selection, action: \.selection) {
            WatchedButton(store: selection, isSeries: details.series != nil, inMenu: inMenu)
        }
    }

    @ViewBuilder
    private func downloadButton(_ details: MovieDetailed, inMenu: Bool = false) -> some View {
        if canDownload(details) {
            if inMenu {
                Button { store.send(.downloadTapped) } label: { Label("Скачать", systemImage: "arrow.down.circle") }
                    .labelStyle(.titleAndIcon)
            } else {
                Button {
                    store.send(.downloadTapped)
                } label: {
                    Image(systemName: "arrow.down.circle")
                }
                .buttonStyle(KPIconButtonStyle())
                .kpHint("Скачать")
                .accessibilityLabel(Text(verbatim: "Скачать"))
            }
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
            Image(systemName: store.isBookmarked ? "bookmark.fill" : "bookmark")
        }
        .menuStyle(.button)
        .buttonStyle(KPIconButtonStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: store.isBookmarked ? "В закладках" : "В закладки"))
        .accessibilityAddTraits(.isButton)
        .kpHint(store.isBookmarked ? "В закладках" : "В закладки")
    }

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
