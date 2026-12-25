import AppKit
import Defaults
import SwiftUI

/// Says at launch that the history didn't open, where the old file is, and how to bring back a saved copy.
struct HistoryTroubleAlert: ViewModifier {
    @Bindable private var ui = AppUI.shared
    @Default(.isLoggedIn) private var isLoggedIn
    @Environment(\.openSettings) private var openSettings

    private var isPresented: Binding<Bool> {
        Binding { ui.historyTrouble != nil } set: { if !$0 { ui.historyTrouble = nil } }
    }

    func body(content: Content) -> some View {
        content.alert(Text(verbatim: "История просмотров не открылась"), isPresented: isPresented, presenting: ui.historyTrouble) { trouble in
            if case let .replaced(file) = trouble {
                // The settings show the history only to someone signed in.
                if isLoggedIn {
                    Button {
                        ui.settingsSection = .data
                        openSettings()
                    } label: {
                        Text(verbatim: "Загрузить копию…")
                    }
                }
                Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: { Text(verbatim: "Показать файл") }
            }
            Button(role: .cancel) {} label: { Text(verbatim: "Закрыть") }
        } message: { trouble in
            switch trouble {
            case let .replaced(file):
                Text(verbatim: "Похоже, файл истории на этом Mac повреждён, поэтому начата новая история. Прежний файл сохранён: «\(file.lastPathComponent)».\n\nЕсли у вас есть копия истории, загрузите её в «Настройки → Данные».")
            case .unavailable:
                Text(verbatim: "Сейчас файл истории недоступен: возможно, на диске нет места или файл занят. Он остался на месте.\n\nПока вы не перезапустите приложение, просмотры не сохранятся в истории. Освободите место на диске и откройте \(AppInfo.name) снова.")
            }
        }
    }
}
