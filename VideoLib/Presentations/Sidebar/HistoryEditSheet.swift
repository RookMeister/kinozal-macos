import Defaults
import SwiftUI

/// «Изменить дату…»: when it was really watched, one line or a series' of a day. Nothing goes to the site or MyShows.
struct HistoryEditSheet: View {
    let lines: [HistoryLine]

    @Environment(\.dismiss) private var dismiss
    @State private var date: Date

    init(lines: [HistoryLine]) {
        self.lines = lines
        _date = State(initialValue: min(lines.last?.end ?? .now, .now))
    }

    /// Of several only the day is chosen: each keeps its own time.
    private var hasTime: Bool { lines.count == 1 && lines.allSatisfy(\.hasTime) }

    private func edit(_ date: ((HistoryLine) -> Date)?) {
        var edits = Defaults[.historyEdits]
        for line in lines { edits[line.key] = HistoryEdit.dated(date?(line), after: edits[line.key], now: .now) }
        Defaults[.historyEdits] = edits
    }

    var body: some View {
        KPSheet(title: "Когда вы это посмотрели", subtitle: lines.fullName, symbol: "calendar", width: 380) {
            DatePicker(selection: $date, in: ...Date.now, displayedComponents: hasTime ? [.date, .hourAndMinute] : .date) {
                Text(verbatim: "Дата просмотра")
            }
            .datePickerStyle(.graphical)
            .labelsHidden()
            .environment(\.locale, Locale(identifier: "ru"))
            .frame(maxWidth: .infinity)

            Text(verbatim: "Дата изменится только в «Истории» и «Итогах». На сайте и в MyShows всё останется как есть.")
                .font(KP.font(12.5))
                .foregroundStyle(KP.fg55)
                .fixedSize(horizontal: false, vertical: true)

            HStack(spacing: 10) {
                if lines.contains(where: \.isMoved) {
                    Button {
                        edit(nil)
                        dismiss()
                    } label: { Text(verbatim: "Вернуть прежнюю") }
                        .buttonStyle(KPSecondaryButtonStyle(size: 13))
                }
                Spacer()
                Button {
                    edit { hasTime ? HistoryEdit.date(date, hasTime: true, now: .now) : HistoryEdit.date($0.end, on: date, hasTime: $0.hasTime, now: .now) }
                    dismiss()
                } label: { Text(verbatim: "Сохранить") }
                    .buttonStyle(KPSheetButtonStyle(primary: true, width: 130))
                    .keyboardShortcut(.defaultAction)
            }
            .padding(.top, 4)
        }
    }
}
