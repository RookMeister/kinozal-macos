import ComposableArchitecture
import Defaults
import SwiftUI

/// The account, opened from the bottom of the sidebar: premium, the lists at a glance, MyShows, and what this Mac keeps
/// (downloads, history). Laid out as macOS lays out its settings: grouped rows.
struct ProfileView: View {
    @Bindable var store: StoreOf<AppFeature>

    @Default(.isUserPremium) private var isUserPremium
    @Default(.mirror) private var mirror
    @Default(.siteProfile) private var siteProfile
    @Environment(Downloader.self) private var downloader
    @Environment(\.kpWatchHistory) private var history
    @Environment(\.openSettings) private var openSettings

    @State private var myShowsConnected = MyShowsToken.isSet
    @State private var myShowsEvent: MyShowsEvent?

    var body: some View {
        ScrollView(.vertical) {
            VStack(alignment: .leading, spacing: 22) {
                group {
                    HStack(spacing: 14) {
                        AccountAvatar(url: siteProfile?.avatar, size: 56)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(verbatim: siteProfile.map(\.nickname).flatMap { $0.isEmpty ? nil : $0 } ?? "Аккаунт сайта")
                                .font(.title2.weight(.semibold))
                            Text(verbatim: mirror.host() ?? "")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("Выйти") {
                            store.isSignOutPresented = true
                        }
                    }
                    .padding(.vertical, 4)
                }

                section("Аккаунт") {
                    line(row("Premium", symbol: "crown.fill", tint: .orange)) {
                        if let isUserPremium, !KPDemo.isOn {
                            Text(verbatim: "\(isUserPremium) дн. · до \(Self.premiumEnd(days: isUserPremium))")
                                .foregroundStyle(.secondary)
                        } else {
                            Text(verbatim: "Нет").foregroundStyle(.secondary)
                        }
                        Link(destination: mirror.appending(path: "payments", directoryHint: .notDirectory)) {
                            Text(verbatim: isUserPremium == nil ? "Купить" : "Продлить")
                        }
                    }
                    Divider()
                    line(row("Библиотека", symbol: "chart.bar.fill", tint: .blue)) {
                        Text(verbatim: listsLine).foregroundStyle(.secondary)
                    }
                    Divider()
                    line(row("MyShows", symbol: "checkmark.seal.fill", tint: .green)) {
                        Text(verbatim: myShowsLine)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                        Button("Настроить") {
                            AppUI.shared.settingsSection = .myShows
                            openSettings()
                        }
                    }
                }

                section("Это устройство") {
                    line(row("Загрузки", symbol: "arrow.down.circle.fill", tint: .gray)) {
                        Text(verbatim: downloader.downloads.isEmpty ? "Нет загрузок" : "В списке: \(downloader.downloads.count)")
                            .foregroundStyle(.secondary)
                    }
                    Divider()
                    line(row("История на этом Mac", symbol: "clock.arrow.circlepath", tint: .gray)) {
                        Text(verbatim: "Мест просмотра: \(history.byId.count)")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .font(.body)
            .frame(width: 640)
            .padding(.top, 70)
            .padding(.bottom, 40)
            .frame(maxWidth: .infinity)
        }
        .background(KP.bg)
        .task {
            myShowsConnected = MyShowsToken.isSet
            myShowsEvent = await MyShowsScrobbler.shared.lastEvent
        }
        .onAppear {
            if store.watchingLater.movies.data == nil {
                store.send(.watchingLater(.onAppear))
            }
        }
    }

    /// A rounded box of rows, as in System Settings.
    private func group<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            content()
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(KP.surface))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(KP.line))
    }

    private func section<Content: View>(_ title: String, @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: title)
                .font(.headline)
                .padding(.leading, 4)
            group(content)
        }
    }

    private func line<Label: View, Value: View>(_ label: Label, @ViewBuilder value: () -> Value) -> some View {
        HStack(spacing: 8) {
            label
            Spacer(minLength: 12)
            value()
        }
    }

    /// A row's name with its coloured square icon, as in System Settings.
    private func row(_ title: String, symbol: String, tint: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(tint.gradient))
            Text(verbatim: title)
        }
    }

    /// «Смотрю 10 · Просмотрено 214 · Перестал 38».
    private var listsLine: String {
        let segments = store.watchingLater.segments.values
        guard store.watchingLater.movies.data != nil else { return "Загружается…" }
        let count = { (segment: WatchingSegment) in segments.count { $0 == segment } }
        return "Смотрю \(count(.watching)) · Буду \(count(.planned)) · Перестал \(count(.dropped)) · Просмотрено \(count(.watched))"
    }

    private var myShowsLine: String {
        guard myShowsConnected else { return "Не подключён" }
        guard let myShowsEvent else { return "Подключён" }
        if case .scrobbled = myShowsEvent.outcome { return "Подключён · отмечено: \(myShowsEvent.label)" }
        return "Подключён"
    }

    /// The site gives days left; the day it ends is counted from today.
    private static func premiumEnd(days: Int) -> String {
        let end = Calendar.current.date(byAdding: .day, value: days, to: .now) ?? .now
        return end.formatted(.dateTime.day().month(.wide))
    }
}

/// «Загрузки» in the sidebar: what's downloading, and the folder.
struct DownloadsPage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            KPScreenHeader(title: "Загрузки", subtitle: "Папка «Загрузки › \(Downloader.folderName)»") {
                Button {
                    guard let folder = Downloader.folderURL else { return }
                    let target = FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) ? folder : folder.deletingLastPathComponent()
                    NSWorkspace.shared.open(target)
                } label: {
                    Label("Показать в Finder", systemImage: "folder")
                }
                .buttonStyle(KPSecondaryButtonStyle(size: 13))
            }

            DownloadsView()
                .frame(maxWidth: 760, alignment: .leading)
                .padding(.horizontal, KP.gutter)

            Spacer(minLength: 0)
        }
        .kpBelowTopBar()
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .kpScreenBackground()
    }
}
