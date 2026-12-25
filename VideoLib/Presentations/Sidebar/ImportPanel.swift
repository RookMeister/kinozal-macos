import Defaults
import SwiftUI
import UniformTypeIdentifiers

/// «История»: a file of MyShows, and what the site is told of it.
struct ImportPanel: View {
    let titles: [ImportedTitle]
    let episodes: [ImportedEpisode]

    @Default(.isLoggedIn) private var isLoggedIn
    /// What's said of a refusal follows them.
    @Default(.importTurns) private var turns
    @Default(.siteBan) private var siteBan
    @Environment(\.openWindow) private var openWindow
    @State private var sync = ImportSync.shared
    @State private var isImporting = false
    @State private var isReading = false
    @State private var result: String?
    @State private var isRemoving = false

    @State private var isAsking = false

    private static let xlsx = UTType("org.openxmlformats.spreadsheetml.sheet") ?? .data

    private func count(_ states: ImportSync.State...) -> Int {
        let states = Set(states.map(\.rawValue))
        return titles.count { states.contains($0.sync) }
    }

    var body: some View {
        // Counted once a pass: there may be thousands.
        let all = titles.isEmpty ? [] : ImportedHistory.forSite(titles, episodes)
        let waiting = all.filter(\.sync.isEmpty)
        VStack(alignment: .leading, spacing: 12) {
            files
            if !titles.isEmpty { imported(waiting, of: all.count) }
        }
        .padding(.horizontal, KP.gutter)
        .onAppear { sync.isShown = true }
        .onDisappear { sync.isShown = false }
        .onChange(of: sync.isReady, initial: true) {
            guard sync.isReady else { return }
            sync.isReady = false
            openWindow(id: Windows.importChoice.id)
        }
        // Changes nothing on the site, so an accidental press does no harm.
        .alert(Text(verbatim: "Сверить с сайтом?"), isPresented: $isAsking) {
            Button { sync.check() } label: { Text(verbatim: "Сверить") }
            Button(role: .cancel) {} label: { Text(verbatim: "Не сейчас") }
        } message: {
            let series = waiting.count(where: \.isSeries)
            Text(verbatim: ImportText.check(series: series, films: waiting.count - series, minutes: ImportPace.minutes(requests: ImportPace.requests(series: series, films: waiting.count - series))) ?? "")
        }
        .alert(Text(verbatim: "Удалить импортированное?"), isPresented: $isRemoving) {
            Button(role: .cancel) {} label: { Text(verbatim: "Отмена") }
            Button(role: .destructive) {
                let account = Defaults[.historyAccount]
                sync.stop()
                Task {
                    do {
                        try await ImportedHistory.removeAll(of: account)
                        result = "Импортированное удалено"
                    } catch { result = "Не удалось удалить импортированное" }
                }
            } label: { Text(verbatim: "Удалить") }
        } message: {
            Text(verbatim: ImportText.removal(sent: count(.sent)))
        }
    }

    // MARK: The file

    private var files: some View {
        HStack(spacing: 8) {
            button(isReading ? "Читаем файл…" : "Импорт…") { isImporting = true }
                .disabled(isReading)
                .help("Файл .xlsx из профиля MyShows")
                .fileImporter(isPresented: $isImporting, allowedContentTypes: [Self.xlsx]) { answer in
                    if case let .success(url) = answer { read(url) }
                }
            if let result { note(result) }
        }
    }

    private func read(_ url: URL) {
        isReading = true
        result = nil
        let account = Defaults[.historyAccount]
        Task {
            defer { isReading = false }
            do {
                let file = try await Task.detached(priority: .userInitiated) {
                    let hasAccess = url.startAccessingSecurityScopedResource()
                    defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
                    return try MyShowsFile(Data(contentsOf: url))
                }.value
                let added = try await ImportedHistory.add(file, to: account)
                result = added == 0 ? "Нового в файле нет" : "Прочитано: \(added.counted("новый просмотр", "новых просмотра", "новых просмотров"))"
                // The panel hears of the new lines a moment later.
                try? await Task.sleep(for: .milliseconds(600))
                if added > 0, isLoggedIn, try await ImportedHistory.hasWaiting(), !sync.isRunning { isAsking = true }
            } catch Spreadsheet.Failure.tooBig {
                result = "Файл слишком большой"
            } catch Spreadsheet.Failure.damaged {
                result = "Файл повреждён"
            } catch is Spreadsheet.Failure, is MyShowsFile.Failure {
                result = "Это не файл просмотров из MyShows"
            } catch {
                result = "Не удалось прочитать файл"
            }
        }
    }

    // MARK: The site

    private func imported(_ left: [ImportedTitle], of total: Int) -> some View {
        let (waiting, series) = (left.count, left.count(where: \.isSeries))
        let (checked, chosen) = (total - waiting, count(.agreed, .chosen))
        let added = ImportedHistory.addedCount(titles)
        let status = sync.status(added: added, sent: ImportedHistory.sentCount(titles), checked: checked, total: total, chosen: chosen, series: series, films: waiting - series)
        let showsSent = !sync.isRunning && added > 0
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: "В файле MyShows: \(ImportText.watched(episodes: ImportedHistory.ofSeries(episodes, titles).count, films: titles.count { !$0.isSeries && !$0.day.isEmpty }) ?? "просмотров нет")")
                        .font(KP.font(14, .semibold))
                        .foregroundStyle(KP.fg)
                    ImportStatus(text: status, size: 12.5, opens: showsSent) { show(.sent) }
                }
                Spacer(minLength: 8)
                if sync.isRunning {
                    button("Остановить") { sync.stop() }
                } else if isLoggedIn {
                    if chosen > 0 { ImportGoOnButton(title: "Продолжить отправку") { sync.send() } }
                    if waiting > 0 { ImportGoOnButton(title: checked > 0 ? "Продолжить сверку" : "Сверить с сайтом") { if checked > 0 { sync.check() } else { isAsking = true } } }
                } else if waiting > 0 || chosen > 0 {
                    note("Для сверки войдите на сайт")
                }
                if total > 0 { button(checked == 0 ? "Открыть список" : waiting > 0 ? "Показать сверенные" : "Итог сверки") { openWindow(id: Windows.importChoice.id) } }
                button("Удалить импортированное") { isRemoving = true }
            }
            if sync.isRunning, waiting > 0, Defaults[.importCheckRuns] {
                ProgressView(value: Double(checked), total: Double(total))
                    .tint(KP.accent)
            }
        }
        .panel()
    }

    private func show(_ section: ImportChoice.Section) {
        sync.opens = section
        openWindow(id: Windows.importChoice.id)
    }

    private func button(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(verbatim: title) }
            .buttonStyle(KPSecondaryButtonStyle(size: 13))
    }

    private func note(_ text: String) -> some View {
        Text(verbatim: text)
            .font(KP.font(12.5))
            .foregroundStyle(KP.fg55)
            .lineLimit(2)
    }
}

/// What asks the site. After a refusal it's off until its time comes, and says when that is.
struct ImportGoOnButton: View {
    let title: String
    let action: () -> Void

    @Default(.importTurns) private var turns
    @State private var sync = ImportSync.shared

    var body: some View {
        if let opens = turns.opens {
            // It turns itself on.
            TimelineView(.everyMinute) { _ in button(opens > .now ? "\(title) с \(ImportText.moment(opens, now: .now))" : title, isOff: opens > .now) }
        } else {
            button(title, isOff: false)
        }
    }

    private func button(_ title: String, isOff: Bool) -> some View {
        Button(action: action) { Text(verbatim: title) }
            .buttonStyle(KPSecondaryButtonStyle(size: 13))
            .disabled(isOff || sync.isTrying)
            .opacity(isOff ? 0.45 : 1)
    }
}

private extension View {
    func panel() -> some View {
        padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(KP.surface))
    }
}
