import Defaults
import SwiftUI

/// «Изменить дату…»: when it was really watched, one line or a series' of a day. Nothing goes to the site or MyShows.
struct HistoryEditSheet: View {
    let lines: [HistoryLine]

    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    /// «Как было»: the date from before it was changed by hand.
    @State private var isOriginal = false

    init(lines: [HistoryLine]) {
        self.lines = lines
        _date = State(initialValue: Self.shown(lines))
    }

    private static func shown(_ lines: [HistoryLine]) -> Date { min(lines.last?.end ?? .now, .now) }

    /// Of several only the day is chosen: each keeps its own time.
    private var hasTime: Bool { lines.count == 1 && lines.allSatisfy(\.hasTime) }
    private var isMoved: Bool { lines.contains(where: \.isMoved) }
    private var original: Date { min(lines.last.map { $0.original ?? $0.end } ?? .now, .now) }

    private func save() {
        defer { dismiss() }
        // Nothing was chosen.
        guard isOriginal ? isMoved : date != Self.shown(lines) else { return }
        var edits = Defaults[.historyEdits]
        for line in lines {
            let end = isOriginal ? nil : hasTime ? HistoryEdit.date(date, hasTime: true, now: .now) : HistoryEdit.date(line.end, on: date, hasTime: line.hasTime, now: .now)
            edits[line.key] = HistoryEdit.dated(end, after: edits[line.key], now: .now)
        }
        Defaults[.historyEdits] = edits
    }

    /// Another day, the time as it is.
    private var day: Binding<Date> {
        Binding { date } set: { new in
            date = HistoryEdit.date(date, on: new, hasTime: true, now: .now)
            isOriginal = false
        }
    }

    private func isDay(_ other: Date) -> Bool { !isOriginal && Calendar.current.isDate(date, inSameDayAs: other) }

    var body: some View {
        KPSheet(title: "Когда вы это посмотрели", symbol: "calendar", width: 420) {
            HStack(spacing: 14) {
                HistoryPoster(url: lines.last?.poster ?? "", isSeries: lines.last?.isSeries ?? false)
                    .frame(width: 48, height: 72)
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: lines.last?.name ?? "")
                        .font(KP.font(15, .semibold))
                        .foregroundStyle(KP.fg)
                        .lineLimit(2)
                    if let what, !what.isEmpty {
                        Text(verbatim: what)
                            .font(KP.font(12.5))
                            .foregroundStyle(KP.fg55)
                            .lineLimit(2)
                    }
                }
                Spacer(minLength: 0)
            }
            .accessibilityElement(children: .combine)

            Text(verbatim: ReleaseDay.long(date))
                .font(KP.font(20, .heavy))
                .foregroundStyle(KP.fg)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .accessibilityLabel(Text(verbatim: "Выбрано: \(ReleaseDay.long(date))"))

            HStack(spacing: 8) {
                KPPill(title: "Сегодня", selected: isDay(.now)) { day.wrappedValue = .now }
                KPPill(title: "Вчера", selected: isDay(yesterday)) { day.wrappedValue = yesterday }
                KPPill(title: "Как было", selected: isOriginal) { (date, isOriginal) = (original, true) }
                Spacer(minLength: 0)
                if hasTime {
                    DatePicker(selection: Binding { date } set: { (date, isOriginal) = (min($0, .now), false) }, displayedComponents: .hourAndMinute) {
                        Text(verbatim: "Время")
                    }
                    .labelsHidden()
                    .environment(\.locale, Locale(identifier: "ru"))
                }
            }

            KPCalendar(day: day)

            Text(verbatim: "Меняется только в «Истории» и «Итогах», на сайте и в MyShows всё останется.")
                .font(KP.font(12))
                .foregroundStyle(KP.fg55)
                .fixedSize(horizontal: false, vertical: true)

            HStack {
                Spacer()
                Button(action: save) { Text(verbatim: "Сохранить") }
                    .buttonStyle(KPSheetButtonStyle(primary: true, width: 130))
                    .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var yesterday: Date { Calendar.current.date(byAdding: .day, value: -1, to: .now) ?? .now }

    private var what: String? {
        lines.count > 1 ? "\(HistoryText.episodes(lines.map { ($0.season, $0.episode) })) · \(lines.count.counted("серия", "серии", "серий"))" : lines.first?.detail
    }
}
