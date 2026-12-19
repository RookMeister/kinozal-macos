import AppKit
import Defaults
import SwiftUI

/// MyShows: the scrobble token (saved in the app's own folder, never shown again), the two switches, and what MyShows said
/// last.
struct MyShowsSettings: View {
    @Default(.myShowsScrobble) private var scrobble
    @Default(.myShowsMarkButton) private var markButton

    @State private var hasToken = MyShowsToken.isSet
    @State private var text = ""
    @State private var status: Status = .idle
    @State private var lastEvent: MyShowsEvent?
    @FocusState private var focused: Bool

    private static let tokenPage = URL(string: "https://myshows.me/profile/watch-history/")!

    private enum Status: Equatable {
        case idle
        case checking
        case saved
        case invalid(String)
        case failed(String)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            SettingsGroup(
                title: "Подключение",
                footer: "Токен выдаётся в MyShows: «Профиль › История просмотров» (нужна подписка PRO). Он хранится только на этом Mac, в данных приложения, и после сохранения не показывается."
            ) {
                if hasToken {
                    SettingsRow(title: "Токен сохранён", subtitle: statusText) {
                        HStack(spacing: 8) {
                            Button(action: recheck) {
                                Text(verbatim: status == .checking ? "Проверяем…" : "Проверить")
                            }
                            .buttonStyle(KPSecondaryButtonStyle(size: 13))
                            .disabled(status == .checking)

                            Button {
                                MyShowsToken.delete()
                                hasToken = false
                                status = .idle
                            } label: {
                                Text(verbatim: "Отключить")
                            }
                            .buttonStyle(KPSecondaryButtonStyle(size: 13))
                        }
                    }
                } else {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 10) {
                            SecureField(text: $text, prompt: Text(verbatim: "Вставьте токен").foregroundStyle(KP.fg38)) {
                                Text(verbatim: "Токен MyShows")
                            }
                            .textFieldStyle(.plain)
                            .font(KP.font(13.5, .medium))
                            .foregroundStyle(KP.fg)
                            .focused($focused)
                            .onSubmit(save)
                            .padding(.horizontal, 12)
                            .frame(height: 34)
                            .background(KP.bg.opacity(0.75), in: .rect(cornerRadius: 10, style: .continuous))
                            .overlay(focused ? KP.fg38 : KP.line, in: .rect(cornerRadius: 10, style: .continuous).stroke(lineWidth: 1))

                            Button(action: save) {
                                Text(verbatim: status == .checking ? "Проверяем…" : "Сохранить")
                            }
                            .buttonStyle(KPSecondaryButtonStyle(size: 13))
                            .disabled(status == .checking || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }

                        HStack(spacing: 12) {
                            if let line = statusText {
                                SettingsStatusLine(text: line, symbol: statusSymbol, tone: statusTone)
                            }
                            Spacer(minLength: 0)
                            Button {
                                NSWorkspace.shared.open(Self.tokenPage)
                            } label: {
                                Text(verbatim: "Где взять токен")
                            }
                            .buttonStyle(.link)
                            .font(KP.font(12.5, .medium))
                        }
                    }
                    .padding(16)
                }
            }

            SettingsGroup(
                title: "Отметки",
                footer: "Пока вы смотрите, MyShows видит, докуда досмотрено. Серия или фильм засчитываются в конце просмотра — на титрах, при закрытии плеера или переходе к другой серии, — если досмотрено больше 80%. Записи с неточным совпадением ждут подтверждения в MyShows; точные можно подтверждать автоматически — это включается в настройках MyShows."
            ) {
                SettingsToggle(title: "Отмечать просмотренное из плеера", subtitle: "Сообщать MyShows, что и докуда вы смотрите", isOn: $scrobble)
                SettingsToggle(title: "Кнопка «Отметить просмотренным»", subtitle: "Отмечать и в MyShows, не только на сайте", isOn: $markButton)
            }

            if let lastEvent {
                SettingsGroup(title: "Последнее событие") {
                    SettingsRow(title: lastEvent.label, subtitle: lastEvent.date.formatted(date: .abbreviated, time: .shortened)) {
                        SettingsStatusLine(text: eventText(lastEvent.outcome), symbol: eventSymbol(lastEvent.outcome), tone: eventTone(lastEvent.outcome))
                            .frame(maxWidth: 260, alignment: .trailing)
                    }
                }
            }
        }
        .animation(.snappy(duration: 0.2), value: hasToken)
        .animation(.snappy(duration: 0.2), value: status)
        .task {
            lastEvent = await MyShowsScrobbler.shared.lastEvent
            for await event in await MyShowsScrobbler.shared.events() {
                lastEvent = event
            }
        }
    }

    // MARK: Status

    private var statusText: String? {
        switch status {
        case .idle: hasToken ? nil : nil
        case .checking: "Проверяем токен…"
        case .saved: "MyShows принял токен"
        case let .invalid(message), let .failed(message): message
        }
    }

    private var statusSymbol: String {
        switch status {
        case .idle, .checking: "clock"
        case .saved: "checkmark.circle.fill"
        case .invalid, .failed: "exclamationmark.triangle.fill"
        }
    }

    private var statusTone: SettingsStatusLine.Tone {
        switch status {
        case .idle, .checking: .quiet
        case .saved: .good
        case .invalid, .failed: .bad
        }
    }

    private func save() {
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, status != .checking else { return }
        guard MyShowsToken.isWellFormed(token) else {
            status = .invalid("В токене только латиница и цифры — похоже, скопировалось что-то лишнее")
            return
        }

        status = .checking
        Task {
            switch await MyShowsScrobbler.shared.check(token) {
            case .ok:
                if MyShowsToken.save(token) {
                    text = ""
                    hasToken = true
                    status = .saved
                } else {
                    status = .failed("Не удалось сохранить токен")
                }
            case .unauthorized:
                status = .invalid("MyShows не принял токен: проверьте его и подписку PRO")
            case let .failed(message):
                status = .failed("Не удалось проверить: \(message)")
            }
        }
    }

    private func recheck() {
        guard let token = MyShowsToken.value else {
            hasToken = false
            return
        }
        status = .checking
        Task {
            switch await MyShowsScrobbler.shared.check(token) {
            case .ok: status = .saved
            case .unauthorized: status = .invalid("Токен больше не принимается — вставьте новый")
            case let .failed(message): status = .failed("Не удалось проверить: \(message)")
            }
        }
    }

    // MARK: Last event

    private func eventText(_ outcome: MyShowsEvent.Outcome) -> String {
        switch outcome {
        case let .scrobbled(match): "Отмечено просмотренным\(matchNote(match))"
        case let .started(match): "Смотрите сейчас\(matchNote(match))"
        case let .failed(message): message
        case .waiting: "Отметится, когда MyShows станет доступен"
        }
    }

    private func matchNote(_ match: String) -> String {
        switch match {
        case "exact": " · точное совпадение"
        case "fuzzy": " · ждёт подтверждения"
        case "ambiguous": " · несколько вариантов, выберите в MyShows"
        case "none": " · не найдено в MyShows"
        default: ""
        }
    }

    private func eventSymbol(_ outcome: MyShowsEvent.Outcome) -> String {
        switch outcome {
        case .scrobbled: "checkmark.circle.fill"
        case .started: "play.circle"
        case .failed: "exclamationmark.triangle.fill"
        case .waiting: "clock"
        }
    }

    private func eventTone(_ outcome: MyShowsEvent.Outcome) -> SettingsStatusLine.Tone {
        switch outcome {
        case let .scrobbled(match): match == "none" || match == "ambiguous" ? .warning : .good
        case let .started(match): match == "none" ? .warning : .quiet
        case .failed: .bad
        case .waiting: .quiet
        }
    }
}
