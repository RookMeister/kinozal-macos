import Defaults
import SwiftUI

/// «История» asks of the episodes ticked in MyShows long after they were watched (see `LateMarks`).
struct LateMarksCard: View {
    let late: [LateTitle]
    @Default(.lateMarks) private var rules
    @Default(.historyEdits) private var edits
    @State private var asked: LateQuestion?

    var body: some View {
        let open = LateTitle.open(late, rules, edits)
        Group {
            if !open.isEmpty {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: ImportText.lateTitle(open))
                            .font(KP.font(14, .semibold))
                            .foregroundStyle(KP.fg)
                        Text(verbatim: "Серии отмечены в файле позже, чем последняя из них на сайте")
                            .font(KP.font(12.5, .medium))
                            .foregroundStyle(KP.fg55)
                    }
                    Spacer(minLength: 8)
                    Button { asked = LateQuestion(open: open) } label: { Text(verbatim: "Посмотреть…") }
                        .buttonStyle(KPSecondaryButtonStyle(size: 13))
                }
                .padding(14)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(KP.surface))
                .padding(.horizontal, KP.gutter)
            }
        }
        .sheet(item: $asked) { LateMarksSheet(open: $0.open) }
    }
}

struct LateQuestion: Identifiable {
    let id = UUID()
    /// As it was when asked: the check may go on finding more.
    let open: [LateTitle.Asked]
}

struct LateMarksSheet: View {
    /// What isn't answered yet.
    @State private var open: [LateTitle.Asked]
    @State private var chosen: Set<String> = []
    @State private var query = ""
    @Environment(\.dismiss) private var dismiss
    @State private var account = Defaults[.historyAccount]

    init(open: [LateTitle.Asked]) {
        _open = State(initialValue: open)
    }

    private var shown: [LateTitle.Asked] {
        let query = query.trimmingCharacters(in: .whitespaces)
        return query.isEmpty ? open : open.filter { $0.title.name.localizedStandardContains(query) }
    }

    var body: some View {
        let shown = shown
        KPSheet(title: ImportText.lateTitle(open), symbol: "calendar.badge.clock", width: 600, height: 560) {
            Text(verbatim: "Сайт помнит только последнюю серию. Раз она была просмотрена раньше, то и серии до неё тоже. Отмеченные ниже получат её день вместо дня из файла, остальные останутся в списке. Это меняет только «Историю» и «Итоги», решение можно вернуть на вкладке «Разные даты».")
                .font(KP.font(12.5))
                .foregroundStyle(KP.fg55)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                Button { chosen.formUnion(shown.map(\.id)) } label: { Text(verbatim: "Выбрать все") }
                    .disabled(shown.allSatisfy { chosen.contains($0.id) })
                Button { chosen = [] } label: { Text(verbatim: "Снять все") }
                    .disabled(chosen.isEmpty)
            }
            .buttonStyle(KPSecondaryButtonStyle(size: 13))
            TextField(text: $query, prompt: Text(verbatim: "Найти по названию").foregroundStyle(KP.fg38)) {
                Text(verbatim: "Найти по названию")
            }
            .textFieldStyle(.plain)
            .font(KP.font(13))
            .foregroundStyle(KP.fg)
            .autocorrectionDisabled()
            .padding(.horizontal, 12)
            .frame(height: 32)
            .kpField()
            ScrollView(.vertical) {
                LazyVStack(spacing: 6) {
                    ForEach(shown) { row($0) }
                }
            }
            .frame(maxHeight: .infinity)
            HStack(spacing: 10) {
                Button { decide(false) } label: { Text(verbatim: "Не менять выбранные") }
                    .buttonStyle(KPSecondaryButtonStyle(size: 13))
                    .help("Оставить отмеченным дни из файла и больше о них не спрашивать")
                    .disabled(chosen.isEmpty)
                    .opacity(chosen.isEmpty ? 0.45 : 1)
                Spacer(minLength: 8)
                Text(verbatim: "Выбрано: \(chosen.count.grouped) из \(open.count.grouped)")
                    .font(KP.font(12))
                    .foregroundStyle(KP.fg55)
                Button { decide(true) } label: { Text(verbatim: "Поправить выбранные") }
                    .buttonStyle(KPSheetButtonStyle(primary: true, width: 200))
                    .keyboardShortcut(.defaultAction)
                    .disabled(chosen.isEmpty)
                    .opacity(chosen.isEmpty ? 0.45 : 1)
            }
        }
    }

    private func row(_ asked: LateTitle.Asked) -> some View {
        Toggle(isOn: Binding { chosen.contains(asked.id) } set: { if $0 { chosen.insert(asked.id) } else { chosen.remove(asked.id) } }) {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: asked.title.name)
                    .font(KP.font(13.5, .semibold))
                    .foregroundStyle(KP.fg)
                Text(verbatim: ImportText.late(asked.group))
                    .font(KP.font(12))
                    .foregroundStyle(KP.fg55)
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .toggleStyle(RowToggleStyle())
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(KP.surface))
    }

    private func decide(_ isAccepted: Bool) {
        // Another account came in meanwhile: this was about the last one's.
        if account == Defaults[.historyAccount] {
            LateTitle.decide(open.filter { chosen.contains($0.id) }, isAccepted)
        } else { return dismiss() }
        open.removeAll { chosen.contains($0.id) }
        chosen = []
        if open.isEmpty { dismiss() }
    }
}
