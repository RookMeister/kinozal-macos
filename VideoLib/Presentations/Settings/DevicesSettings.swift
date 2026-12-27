import AppKit
import Defaults
import SwiftUI

/// The user's devices with one history: connecting this Mac to their server, a code for another device, and the list of
/// those connected.
struct DevicesSettings: View {
    @Default(.isLoggedIn) private var isLoggedIn

    private let sync = SyncState.shared

    @State private var address = ""
    @State private var code = ""
    @State private var devices: [SyncServer.Device] = []
    @State private var newCode: SyncServer.Code?
    @State private var isWorking = false
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            if let server = sync.address {
                connected(server)
            } else {
                connecting
            }

            if let failure { SettingsStatusLine(text: failure, symbol: "exclamationmark.triangle.fill", tone: .bad) }
        }
        .animation(.snappy(duration: 0.2), value: sync.address)
        .animation(.snappy(duration: 0.2), value: newCode)
        .task(id: sync.address) { await readDevices() }
    }

    // MARK: Not connected

    private var connecting: some View {
        SettingsGroup(
            title: "Подключение",
            footer: "История идёт через ваш собственный сервер. На него попадает, что, когда и до какого места вы смотрели, номер аккаунта на сайте и ссылки на обложки. Пароль и видео туда не отправляются. Код показывает уже подключённое устройство: «Настройки» › «Устройства»."
        ) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    field("Адрес сервера", prompt: "Адрес сервера", text: $address)
                    field("Код", prompt: "Код", text: $code).frame(width: 130)

                    Button(action: connect) {
                        Text(verbatim: isWorking ? "Подключаем…" : "Подключить")
                    }
                    .buttonStyle(KPSecondaryButtonStyle(size: 13))
                    .disabled(isWorking || address.isEmpty || code.isEmpty)
                }
            }
            .padding(16)
        }
    }

    private func field(_ title: String, prompt: String, text: Binding<String>) -> some View {
        TextField(text: text, prompt: Text(verbatim: prompt).foregroundStyle(KP.fg38)) { Text(verbatim: title) }
            .textFieldStyle(.plain)
            .autocorrectionDisabled()
            .font(KP.font(13.5, .medium))
            .foregroundStyle(KP.fg)
            .onSubmit(connect)
            .padding(.horizontal, 12)
            .frame(height: 34)
            .background(KP.bg.opacity(0.75), in: .rect(cornerRadius: 10, style: .continuous))
            .overlay(KP.line, in: .rect(cornerRadius: 10, style: .continuous).stroke(lineWidth: 1))
    }

    private func connect() {
        guard !isWorking, !address.isEmpty, !code.isEmpty else { return }
        guard let server = SyncJournal.server(address) else {
            failure = "Адрес сервера выглядит так: имя.pages.dev"
            return
        }
        work {
            try await HistorySync.shared.connect(server, code: code, name: Host.current().localizedName ?? "Mac")
            code = ""
        }
    }

    // MARK: Connected

    @ViewBuilder
    private func connected(_ server: URL) -> some View {
        SettingsGroup(title: "Синхронизация", footer: isLoggedIn ? nil : "Войдите на сайт: у каждого аккаунта своя история, и без входа она не передаётся.") {
            SettingsRow(title: server.host() ?? "", subtitle: status) {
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
                            newCode = nil
                        }
                    } label: {
                        Text(verbatim: "Отключить")
                    }
                    .buttonStyle(KPSecondaryButtonStyle(size: 13))
                    .help("История на этом Mac останется")
                }
            }
        }

        SettingsGroup(title: "Устройства") {
            ForEach(devices) { device in
                SettingsRow(title: device.name, subtitle: device.isThis ? "Этот Mac" : "На связи: \(device.seen.formatted(date: .abbreviated, time: .shortened))") {
                    if !device.isThis {
                        Button {
                            work {
                                try await HistorySync.shared.remove(device)
                                await readDevices()
                            }
                        } label: {
                            Text(verbatim: "Убрать")
                        }
                        .buttonStyle(KPSecondaryButtonStyle(size: 13))
                    }
                }
            }

            if let newCode {
                SettingsRow(title: newCode.shown, subtitle: "Введите на новом устройстве код и адрес \(server.host() ?? ""). Действует до \(newCode.ends.formatted(date: .omitted, time: .shortened)), один раз") {
                    Button {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(newCode.shown, forType: .string)
                    } label: {
                        Text(verbatim: "Скопировать")
                    }
                    .buttonStyle(KPSecondaryButtonStyle(size: 13))
                }
                .textSelection(.enabled)
                // Until it's used or out of time: the new device then shows up in the list.
                .task(id: newCode) {
                    let known = devices.count
                    while !Task.isCancelled, newCode.ends > .now, devices.count == known {
                        try? await Task.sleep(for: .seconds(5))
                        await readDevices()
                    }
                    if !Task.isCancelled { self.newCode = nil }
                }
            } else {
                SettingsRow(title: "Новое устройство", subtitle: "Подключается по короткому коду") {
                    Button {
                        work { newCode = try await HistorySync.shared.newCode() }
                    } label: {
                        Text(verbatim: "Показать код")
                    }
                    .buttonStyle(KPSecondaryButtonStyle(size: 13))
                    .disabled(isWorking)
                }
            }
        }
    }

    private var status: String {
        if let trouble = sync.trouble { return trouble }
        if sync.isRunning { return "Обновляем…" }
        return sync.lastAt.map { "Обновлено в \($0.formatted(date: .omitted, time: .standard))" } ?? "Ещё не обновлялось"
    }

    private func readDevices() async {
        guard sync.address != nil else { return devices = [] }
        if let list = try? await HistorySync.shared.devices() { devices = list }
    }

    private func work(_ action: @escaping @MainActor () async throws -> Void) {
        isWorking = true
        failure = nil
        Task {
            defer { isWorking = false }
            do {
                try await action()
            } catch {
                failure = (error as? SyncServer.Failure)?.text ?? "Не получилось: \(error.localizedDescription)"
            }
        }
    }
}
