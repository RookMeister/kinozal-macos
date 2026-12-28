import AppKit
import Defaults
import SwiftUI

/// The user's devices with one history: connecting this Mac to their Yandex Disk, the code another device needs, and the list
/// of those connected.
struct DevicesSettings: View {
    @Default(.isLoggedIn) private var isLoggedIn

    private let sync = SyncState.shared

    @State private var client = ""
    @State private var signIn: YandexDisk.SignIn?
    @State private var yandexCode = ""
    /// Yandex has let the app in, but it isn't connected yet.
    @State private var token: YandexDisk.Token?
    @State private var key = ""
    @State private var isKeyShown = false
    @State private var isWorking = false
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let connection = sync.connection {
                connected(until: connection.ends, key: connection.key)
            } else {
                connecting
            }

            if let failure { SettingsStatusLine(text: failure, symbol: "exclamationmark.triangle.fill", tone: .bad) }
        }
        .animation(.snappy(duration: 0.2), value: sync.connection)
        .animation(.snappy(duration: 0.2), value: signIn == nil)
    }

    // MARK: Not connected

    private var connecting: some View {
        SettingsGroup(
            title: "Яндекс Диск",
            footer: "История хранится в папке приложения на вашем Диске: что, когда и до какого места вы смотрели, и ссылки на обложки. Она зашифрована, без кода её не прочитать. Другие файлы на Диске КиноЗал не видит. Пароль и видео туда не отправляются."
        ) {
            entry("ClientID приложения, которое вы создали в Яндексе") {
                field("ClientID", prompt: "ClientID", text: $client, submit: { openYandex(client) })
                button("Войти в Яндекс", isOff: client.isEmpty) { openYandex(client) }
            }
            if signIn != nil { codeEntry }
        }
    }

    /// The page in the browser shows it.
    private var codeEntry: some View {
        entry("Разрешите доступ в браузере и введите код, который покажет Яндекс." + (sync.connection == nil ? " Код истории нужен, только если он уже есть: с другого Mac или прежний. Без него КиноЗал создаст новый." : "")) {
            field("Код Яндекса", prompt: "Код Яндекса", text: $yandexCode, submit: enterCode)
            if sync.connection == nil { field("Код истории", prompt: "Код истории, если есть", text: $key, submit: enterCode) }
            button(isWorking ? "Проверяем…" : "Продолжить", isOff: yandexCode.isEmpty, action: enterCode)
        }
    }

    private func entry(_ hint: String, @ViewBuilder _ controls: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: hint)
                .font(KP.font(12))
                .foregroundStyle(KP.fg55)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) { controls() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
    }

    private func button(_ title: String, isOff: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(verbatim: title) }
            .buttonStyle(KPSecondaryButtonStyle(size: 13))
            .disabled(isWorking || isOff)
    }

    private func openYandex(_ client: String) {
        let client = client.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard client.count == 32, client.allSatisfy(\.isHexDigit) else {
            failure = "ClientID — это 32 знака, цифры и буквы от a до f"
            return
        }
        failure = nil
        yandexCode = ""
        token = nil
        let new = YandexDisk.SignIn(client: client)
        signIn = new
        NSWorkspace.shared.open(new.page)
    }

    private func enterCode() {
        guard let signIn, !isWorking, !yandexCode.isEmpty else { return }
        let typed = HistoryFiles.Key(key)
        guard typed != nil || key.allSatisfy(\.isWhitespace) else {
            failure = "В коде истории 16 знаков: цифры и латинские буквы"
            return
        }
        work {
            // Yandex takes its code once: if the history's one was mistyped, only that is entered again.
            if token == nil { token = try await signIn.token(yandexCode) }
            guard let token else { return }
            if sync.connection != nil {
                try await HistorySync.shared.signInAgain(token)
            } else {
                try await HistorySync.shared.connect(token, key: typed)
                isKeyShown = true
            }
            self.signIn = nil
            self.token = nil
            yandexCode = ""
            key = ""
        }
    }

    // MARK: Connected

    @ViewBuilder
    private func connected(until ends: Date, key: String) -> some View {
        exchange(until: ends)

        // A month ahead, so it doesn't stop in the middle of a series.
        if sync.isRefused || ends < .now.addingTimeInterval(30 * 24 * 3600) {
            SettingsGroup(title: "Вход в Яндекс") {
                SettingsRow(title: "Войти ещё раз", subtitle: "Яндекс пускает на год. История и код останутся прежними") {
                    button("Войти в Яндекс") { if let client = YandexDisk.saved.read()?.client { openYandex(client) } }
                }
                if signIn != nil { codeEntry }
            }
        }

        SettingsGroup(title: "Устройства", footer: "Запишите код: если он потеряется вместе со всеми устройствами, историю на Диске будет не прочитать.") {
            ForEach(sync.peers) { peer in
                SettingsRow(title: peer.name, subtitle: Self.subtitle(of: peer)) {}
            }

            SettingsRow(title: isKeyShown ? key : "Код для нового устройства", subtitle: "На новом устройстве войдите в тот же Яндекс и введите этот код") {
                HStack(spacing: 8) {
                    if isKeyShown {
                        button("Скопировать") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(key, forType: .string)
                        }
                    }
                    button(isKeyShown ? "Скрыть" : "Показать") { isKeyShown.toggle() }
                }
            }
            .textSelection(.enabled)
        }
    }

    private static func subtitle(of peer: SyncState.Peer) -> String {
        let changed = peer.changed.map { "Последнее изменение: \($0.formatted(date: .abbreviated, time: .shortened))" }
        return [peer.isThis ? "Этот Mac" : nil, changed].compactMap(\.self).joined(separator: " · ")
    }

    private func exchange(until ends: Date) -> some View {
        SettingsGroup(title: "Синхронизация", footer: isLoggedIn ? nil : "Войдите на сайт: у каждого аккаунта своя история, и без входа она не передаётся.") {
            SettingsRow(title: "Яндекс Диск", subtitle: "\(status)\nВход действует до \(ends.formatted(date: .long, time: .omitted))") {
                HStack(spacing: 8) {
                    Button {
                        Task { await HistorySync.shared.sync() }
                    } label: {
                        Text(verbatim: "Обновить")
                    }
                    .buttonStyle(KPSecondaryButtonStyle(size: 13))
                    .disabled(sync.isRunning || !isLoggedIn)

                    Button {
                        work {
                            await HistorySync.shared.disconnect()
                            signIn = nil
                            isKeyShown = false
                        }
                    } label: {
                        Text(verbatim: "Отключить")
                    }
                    .buttonStyle(KPSecondaryButtonStyle(size: 13))
                    .help("История на этом Mac останется")
                }
            }
        }
    }

    private func field(_ title: String, prompt: String, text: Binding<String>, submit: @escaping () -> Void) -> some View {
        TextField(text: text, prompt: Text(verbatim: prompt).foregroundStyle(KP.fg38)) { Text(verbatim: title) }
            .textFieldStyle(.plain)
            .autocorrectionDisabled()
            .font(KP.font(13.5, .medium))
            .foregroundStyle(KP.fg)
            .onSubmit(submit)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(KP.bg.opacity(0.75), in: .rect(cornerRadius: 10, style: .continuous))
            .overlay(KP.line, in: .rect(cornerRadius: 10, style: .continuous).stroke(lineWidth: 1))
    }

    private var status: String {
        if let trouble = sync.trouble { return trouble }
        if sync.isRunning { return "Обновляем…" }
        return sync.lastAt.map { "Обновлено в \($0.formatted(date: .omitted, time: .standard))" } ?? "Ещё не обновлялось"
    }

    private func work(_ action: @escaping @MainActor () async throws -> Void) {
        isWorking = true
        failure = nil
        Task {
            defer { isWorking = false }
            do {
                try await action()
            } catch {
                failure = (error as? YandexDisk.Failure)?.text ?? "Не получилось: \(error.localizedDescription)"
            }
        }
    }
}
