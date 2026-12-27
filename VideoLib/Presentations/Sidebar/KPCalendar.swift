import SwiftUI

/// The app's own calendar, one day chosen in it: the arrow keys go by days, the month's name opens the choice of a month
/// and a year. No days ahead of today.
struct KPCalendar: View {
    @Binding var day: Date

    @State private var month: Date
    @State private var isChoosing = false
    /// The year shown in that choice.
    @State private var year: Int
    @FocusState private var isFocused: Bool
    private let calendar = Calendar.current

    init(day: Binding<Date>) {
        _day = day
        _month = State(initialValue: day.wrappedValue)
        _year = State(initialValue: Calendar.current.component(.year, from: day.wrappedValue))
    }

    private static let cell: CGFloat = 40

    var body: some View {
        let grid = MonthGrid(of: month)
        VStack(spacing: 8) {
            header(grid)
            Group {
                if isChoosing { months } else { days(grid) }
            }
            .frame(height: Self.cell * 6 + 28, alignment: .top)
        }
        .focusable()
        .focused($isFocused)
        .focusEffectDisabled()
        .onKeyPress(keys: [.leftArrow, .rightArrow, .upArrow, .downArrow]) { press in
            guard !isChoosing else { return .ignored }
            let step = switch press.key {
            case .leftArrow: -1
            case .rightArrow: 1
            case .upArrow: -7
            default: 7
            }
            day = MonthGrid.moved(day, by: step, now: .now)
            return .handled
        }
        .onAppear { isFocused = true }
        .onChange(of: day) { (month, isChoosing) = (day, false) }
    }

    private func header(_ grid: MonthGrid) -> some View {
        HStack(spacing: 8) {
            Button {
                year = calendar.component(.year, from: month)
                isChoosing.toggle()
            } label: {
                HStack(spacing: 6) {
                    Text(verbatim: grid.title())
                        .font(KP.font(15, .bold))
                        .foregroundStyle(KP.fg)
                    KPFoldArrow(isOpen: isChoosing, size: 10)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("Выбрать месяц и год")
            .accessibilityLabel(Text(verbatim: "\(grid.title()), выбрать месяц и год"))
            Spacer()
            if !isChoosing {
                arrow("chevron.left", "Предыдущий месяц", grid.moved(-1, now: .now)) { month = $0 }
                arrow("chevron.right", "Следующий месяц", grid.moved(1, now: .now)) { month = $0 }
            }
        }
        .frame(height: 30)
    }

    private func arrow<Value>(_ symbol: String, _ name: String, _ value: Value?, _ action: @escaping (Value) -> Void) -> some View {
        Button { if let value { action(value) } } label: { Image(systemName: symbol) }
            .buttonStyle(KPIconButtonStyle(diameter: 28))
            .disabled(value == nil)
            .opacity(value == nil ? 0.35 : 1)
            .accessibilityLabel(Text(verbatim: name))
    }

    private func days(_ grid: MonthGrid) -> some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: 0), count: 7)
        return VStack(spacing: 4) {
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(MonthGrid.weekdays, id: \.self) { name in
                    Text(verbatim: name)
                        .font(KP.font(12, .semibold))
                        .foregroundStyle(KP.fg38)
                        .frame(height: 24)
                }
            }
            .accessibilityHidden(true)
            LazyVGrid(columns: columns, spacing: 0) {
                ForEach(Array(grid.days.enumerated()), id: \.offset) { _, date in
                    if let date { cell(date) } else { Color.clear.frame(height: Self.cell).accessibilityHidden(true) }
                }
            }
        }
    }

    private func cell(_ date: Date) -> some View {
        let isChosen = calendar.isDate(date, inSameDayAs: day)
        let isToday = calendar.isDateInToday(date)
        let isAvailable = MonthGrid.isAvailable(date, now: .now)
        return Button { day = date } label: {
            Text(verbatim: "\(calendar.component(.day, from: date))")
                .font(KP.font(15, isChosen || isToday ? .bold : .medium).monospacedDigit())
                .foregroundStyle(isChosen ? KP.onAccent : isAvailable ? KP.fg : KP.fg.opacity(0.22))
                .frame(width: 36, height: 36)
                .background { if isChosen { Circle().fill(KP.accent) } }
                .overlay { if isToday, !isChosen { Circle().strokeBorder(KP.accent, lineWidth: 1.5) } }
                .frame(maxWidth: .infinity)
                .frame(height: Self.cell)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .focusable(false)
        .disabled(!isAvailable)
        .accessibilityLabel(Text(verbatim: ReleaseDay.long(date) + (isToday ? ", сегодня" : "")))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }

    private var months: some View {
        let now = calendar.component(.year, from: .now)
        return VStack(spacing: 12) {
            HStack(spacing: 12) {
                arrow("chevron.left", "Предыдущий год", year > MonthGrid.firstYear ? year - 1 : nil) { year = $0 }
                Text(verbatim: "\(year)")
                    .font(KP.font(17, .bold).monospacedDigit())
                    .foregroundStyle(KP.fg)
                    .frame(width: 64)
                arrow("chevron.right", "Следующий год", year < now ? year + 1 : nil) { year = $0 }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(1 ... 12, id: \.self) { number in
                    if let start = calendar.date(from: DateComponents(year: year, month: number)) { choice(start, number) }
                }
            }
        }
    }

    private func choice(_ start: Date, _ number: Int) -> some View {
        let isShown = calendar.isDate(start, equalTo: month, toGranularity: .month)
        let isAvailable = MonthGrid.isAvailable(month: start, now: .now)
        return Button { (month, isChoosing) = (start, false) } label: {
            Text(verbatim: MonthGrid.months[number - 1])
                .font(KP.font(14, isShown ? .bold : .medium))
                .foregroundStyle(isShown ? KP.onAccent : isAvailable ? KP.fg : KP.fg.opacity(0.22))
                .frame(maxWidth: .infinity)
                .frame(height: 44)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(isShown ? KP.accent : KP.surface))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!isAvailable)
        .accessibilityLabel(Text(verbatim: "\(MonthGrid.months[number - 1]) \(year)"))
        .accessibilityAddTraits(isShown ? .isSelected : [])
    }
}
