import AppKit
import SwiftUI

/// Says at launch that the history didn't open and where the old file is.
struct HistoryTroubleAlert: ViewModifier {
    @Bindable private var ui = AppUI.shared

    private var isPresented: Binding<Bool> {
        Binding { ui.historyTrouble != nil } set: { if !$0 { ui.historyTrouble = nil } }
    }

    func body(content: Content) -> some View {
        content.alert(Text(verbatim: "История просмотров не открылась"), isPresented: isPresented, presenting: ui.historyTrouble) { trouble in
            if case let .replaced(file) = trouble {
                Button { NSWorkspace.shared.activateFileViewerSelecting([file]) } label: { Text(verbatim: "Показать файл") }
            }
            Button(role: .cancel) {} label: { Text(verbatim: "Закрыть") }
        } message: { trouble in
            switch trouble {
            case let .replaced(file):
                Text(verbatim: "Похоже, файл истории на этом Mac повреждён, поэтому начата новая история. Прежний файл сохранён: «\(file.lastPathComponent)».")
            case .unavailable:
                Text(verbatim: "Сейчас файл истории недоступен: возможно, на диске нет места или файл занят. Он остался на месте.\n\nПока вы не перезапустите приложение, просмотры не сохранятся в истории. Освободите место на диске и откройте \(AppInfo.name) снова.")
            }
        }
    }
}
