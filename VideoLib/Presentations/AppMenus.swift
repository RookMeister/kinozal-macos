import ComposableArchitecture
import Defaults
import SwiftUI

/// What the menu bar does in the main window.
struct MainWindowActions {
    let store: StoreOf<AppFeature>
    let goBack: () -> Void
    let isSidebarHidden: Bool
    let toggleSidebar: () -> Void
}

extension FocusedValues {
    /// The main window, while it's in front.
    @Entry var mainWindow: MainWindowActions?
    /// The player, while its window is in front.
    @Entry var player: StoreOf<PlayerFeature>?
}

/// «Переход»: the sidebar's sections, for the main window. Off while another window is in front: Settings has its own
/// ⌘1…⌘8, and in the player a section would open behind the film.
struct GoCommands: Commands {
    var body: some Commands {
        CommandMenu(Text(verbatim: "Переход")) { GoMenu() }
    }
}

private struct GoMenu: View {
    @FocusedValue(\.mainWindow) private var window
    @Default(.isLoggedIn) private var isLoggedIn

    var body: some View {
        Button { window?.goBack() } label: { Text(verbatim: "Назад") }
            .keyboardShortcut("[", modifiers: .command)
            .disabled(window?.store.path.isEmpty ?? true)

        Divider()

        Button {
            window?.store.open(.tab(.search))
            AppUI.shared.searchRequests += 1
        } label: { Text(verbatim: "Поиск") }
            .keyboardShortcut("f", modifiers: .command)
            .disabled(window == nil)
        item(.tab(.home), "1")
        item(.tab(.newEpisodes), "2")
        item(.tab(.upcoming), "3")

        Divider()

        Menu {
            ForEach(CatalogSection.allCases) { item(.tab(.catalog($0))) }
            item(.tab(.collections))
        } label: { Text(verbatim: "Каталог") }
        item(.list(.watching), "4")
        item(.list(.planned), "5")
        item(.list(.dropped), "6")
        item(.list(.watched), "7")
        item(.tab(.bookmarks), "8")

        Divider()

        item(.tab(.history), "9")
        item(.tab(.downloads), "l", [.command, .option])
        item(.tab(.profile))
    }

    /// The same sections as in the sidebar: signed out, only the search and Home open.
    private func item(_ item: SidebarItem, _ key: KeyEquivalent? = nil, _ modifiers: EventModifiers = .command) -> some View {
        Button { window?.store.open(item) } label: { Text(verbatim: item.title) }
            .keyboardShortcut(key.map { KeyboardShortcut($0, modifiers: modifiers) })
            .disabled(window == nil || (!isLoggedIn && item != .tab(.home)))
    }
}

/// «Вид» → «Скрыть боковую панель».
struct SidebarMenuItem: View {
    @FocusedValue(\.mainWindow) private var window

    var body: some View {
        Button { window?.toggleSidebar() } label: {
            Text(verbatim: window?.isSidebarHidden == true ? "Показать боковую панель" : "Скрыть боковую панель")
        }
        .keyboardShortcut("s", modifiers: [.command, .control])
        .disabled(window == nil)
    }
}

/// «Воспроизведение»: the player's controls, while its window is in front.
struct PlaybackCommands: Commands {
    var body: some Commands {
        CommandMenu(Text(verbatim: "Воспроизведение")) { PlaybackMenu() }
    }
}

/// Like the player's own menus, it must not read the time (see PlayerMenus).
private struct PlaybackMenu: View {
    @FocusedValue(\.player) private var player

    var body: some View {
        // The film can't be controlled from here: no player in front, an error on screen, or it's in the small window.
        let isOff = player == nil || player?.error != nil || player?.isPictureInPictureActive == true

        // Space and M only with the player in front: elsewhere they are typed.
        Button { player?.send(.playPauseTapped) } label: { Text(verbatim: player?.wantsPlay == true ? "Пауза" : "Смотреть") }
            .keyboardShortcut(player == nil ? nil : KeyboardShortcut(.space, modifiers: []))
            .disabled(isOff)

        Button { player?.send(.skip(-10)) } label: { Text(verbatim: "Назад на 10 секунд") }
            .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            .disabled(isOff)
        Button { player?.send(.skip(10)) } label: { Text(verbatim: "Вперёд на 10 секунд") }
            .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            .disabled(isOff)

        Divider()

        Button { player?.send(.previousTrackTapped) } label: { Text(verbatim: "Предыдущая серия") }
            .keyboardShortcut(.leftArrow, modifiers: .command)
            .disabled(player?.hasPreviousEpisode != true)
        Button { player?.send(.nextTrackTapped) } label: { Text(verbatim: "Следующая серия") }
            .keyboardShortcut(.rightArrow, modifiers: .command)
            .disabled(player?.hasNextEpisode != true)

        Divider()

        Button { player?.send(.moveCommand(.up)) } label: { Text(verbatim: "Громче") }
            .keyboardShortcut(.upArrow, modifiers: .command)
            .disabled(isOff)
        Button { player?.send(.moveCommand(.down)) } label: { Text(verbatim: "Тише") }
            .keyboardShortcut(.downArrow, modifiers: .command)
            .disabled(isOff)
        Button { player?.send(.toggleMuteTapped) } label: { Text(verbatim: player?.isMuted == true ? "Включить звук" : "Выключить звук") }
            .keyboardShortcut(player == nil ? nil : KeyboardShortcut("m", modifiers: []))
            .disabled(isOff)

        Divider()

        Group {
            if let player, !player.subtitlesOptions.isEmpty {
                PlayerSubtitlesPicker(store: player)
            } else {
                Menu {} label: { Text(verbatim: "Субтитры") }.disabled(true)
            }
            PlayerRatePicker()
                .disabled(player == nil)
        }
        .pickerStyle(.menu)

        Button { player?.send(.pictureInPictureTapped) } label: { Text(verbatim: "Картинка в картинке") }
            .keyboardShortcut("p", modifiers: [.command, .option])
            .disabled(isOff || player?.isPictureInPicturePossible != true)
    }
}

/// «Справка» → «Сочетания клавиш»: also the keys no menu shows.
struct ShortcutsView: View {
    private struct Line: Identifiable {
        let keys: String
        let action: String
        var id: String { keys + action }
    }

    private static let main = [
        Line(keys: "⌘F", action: "Поиск, а в «Истории» поиск по ней"),
        Line(keys: "⌘1 – ⌘9", action: "Разделы (меню «Переход»)"),
        Line(keys: "↑ ↓", action: "Соседний раздел, когда выбрана боковая панель"),
        Line(keys: "⌃⌘S", action: "Скрыть или показать боковую панель"),
        Line(keys: "⌘[", action: "Назад"),
        Line(keys: "⌘R", action: "Обновить страницу"),
        Line(keys: "⌘N", action: "Новая папка в «Закладках»"),
        Line(keys: "⌥⌘L", action: "Загрузки"),
        Line(keys: "⌘W", action: "Закрыть окно"),
        Line(keys: "⌘,", action: "Настройки"),
    ]

    private static let player = [
        Line(keys: "Пробел", action: "Смотреть или пауза"),
        Line(keys: "← →", action: "Назад или вперёд на 10 секунд"),
        Line(keys: "↑ ↓", action: "Громче или тише"),
        Line(keys: "M", action: "Выключить или включить звук"),
        Line(keys: "F", action: "Во весь экран"),
        Line(keys: "⌘← ⌘→", action: "Предыдущая или следующая серия"),
        Line(keys: "⌥⌘P", action: "Картинка в картинке"),
        Line(keys: "Esc", action: "Выйти из полного экрана"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            group("Главное окно", Self.main)
            group("Плеер", Self.player)
        }
        .padding(24)
        .frame(width: 440)
        .background(KP.bg)
    }

    private func group(_ title: String, _ lines: [Line]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: title)
                .font(KP.font(15, .bold))
                .foregroundStyle(KP.fg)
                .accessibilityAddTraits(.isHeader)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 18, verticalSpacing: 8) {
                ForEach(lines) { line in
                    GridRow {
                        Text(verbatim: line.keys)
                            .font(KP.font(13, .semibold))
                            .foregroundStyle(KP.fg)
                            .frame(width: 84, alignment: .leading)
                        Text(verbatim: line.action)
                            .font(KP.font(13))
                            .foregroundStyle(KP.fg70)
                    }
                }
            }
        }
    }
}
