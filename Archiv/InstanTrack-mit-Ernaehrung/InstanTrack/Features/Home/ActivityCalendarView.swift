import SwiftUI
import InstanTrackKit

/// The month behind the streak badge: per day an orange dot for food and a blue one for training.
/// Filled = done/reached, half = tracked but the goal missed, hollow = today still open,
/// faint = missed. Everything comes from data the app collects anyway (food log, workouts, plan).
struct ActivityCalendarView: View {
    @Environment(SessionServices.self) private var session
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var month = Calendar.current.startOfDay(for: .now)
    @State private var selected: Date?

    private var calendar: Calendar { Calendar.current }

    var body: some View {
        let _ = session.store.revision
        let days = session.activityCalendar(month: month)
        let streak = session.foodStreak()

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 12) {
                        stat(value: "\(streak.count)", label: streak.count == 1 ? "Tag Essens-Serie" : "Tage Essens-Serie",
                             symbol: "flame.fill", color: Theme.accent)
                        stat(value: "\(days.filter { $0.training == .done }.count)", label: "Trainings im Monat",
                             symbol: "dumbbell.fill", color: Theme.training)
                    }

                    Card {
                        monthHeader
                        weekdayHeader
                        grid(days)
                    }

                    if let selected, let day = days.first(where: { $0.date == selected }) {
                        DayDetailCard(day: day)
                            .transition(.opacity.combined(with: .move(edge: .bottom)))
                    }

                    legend
                    summary(days)
                }
                .padding()
                .animation(reduceMotion ? nil : Theme.Motion.standard, value: selected)
            }
            .background(Theme.background)
            .navigationTitle("Dein Monat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .task { await session.energy.refreshHealthSteps(from: session.health) }
        }
    }

    // MARK: Header

    private var monthHeader: some View {
        let isCurrent = calendar.isDate(month, equalTo: .now, toGranularity: .month)
        return HStack {
            Button { shiftMonth(-1) } label: {
                Image(systemName: "chevron.left").font(.subheadline.weight(.heavy)).frame(width: 44, height: 40)
            }
            .buttonStyle(.tile(corner: 12))
            .accessibilityLabel("Vorheriger Monat")
            Spacer()
            Text(month.formatted(.dateTime.month(.wide).year().locale(DateText.locale)))
                .font(.headline.weight(.heavy))
                .contentTransition(.numericText())
            Spacer()
            Button { shiftMonth(1) } label: {
                Image(systemName: "chevron.right").font(.subheadline.weight(.heavy)).frame(width: 44, height: 40)
            }
            .buttonStyle(.tile(corner: 12))
            .disabled(isCurrent)
            .opacity(isCurrent ? 0.4 : 1)
            .accessibilityLabel("Nächster Monat")
        }
    }

    private var weekdayHeader: some View {
        HStack(spacing: 0) {
            ForEach(["Mo", "Di", "Mi", "Do", "Fr", "Sa", "So"], id: \.self) { name in
                Text(name).font(.caption.weight(.heavy)).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }
        }
        .accessibilityHidden(true)
    }

    private func grid(_ days: [CalendarDay]) -> some View {
        let leading = days.first.map { TrainingPlan.weekday(of: $0.date, calendar: calendar) - 1 } ?? 0
        let columns = Array(repeating: GridItem(.flexible(), spacing: 4), count: 7)
        return LazyVGrid(columns: columns, spacing: 6) {
            ForEach(0..<leading, id: \.self) { index in
                Color.clear.frame(height: 54).accessibilityHidden(true).id("blank-\(index)")
            }
            ForEach(days) { day in
                Button {
                    guard !day.isFuture else { return }
                    selected = selected == day.date ? nil : day.date
                } label: {
                    CalendarDayCell(day: day, isSelected: selected == day.date)
                }
                .buttonStyle(.plain)
                .disabled(day.isFuture)
            }
        }
    }

    private func shiftMonth(_ delta: Int) {
        guard let next = calendar.date(byAdding: .month, value: delta, to: month),
              next <= Date.now || calendar.isDate(next, equalTo: .now, toGranularity: .month) else { return }
        withAnimation(reduceMotion ? nil : Theme.Motion.standard) {
            month = next
            selected = nil
        }
    }

    // MARK: Stats, legend, summary

    private func stat(value: String, label: String, symbol: String, color: Color) -> some View {
        HStack(spacing: 10) {
            Image(systemName: symbol).font(.title3.weight(.bold)).foregroundStyle(color)
                .frame(width: 40, height: 40)
                .background(color.opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 0) {
                Text(value).font(.title2.weight(.heavy)).monospacedDigit()
                Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary).lineLimit(2)
                    .minimumScaleFactor(0.8)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity)
        .cardSurface()
        .accessibilityElement(children: .combine)
    }

    private var legend: some View {
        Card {
            SectionLabel("So liest du den Kalender")
            HStack(spacing: 16) {
                legendKey(Theme.accent, "Essen")
                legendKey(Theme.training, "Training")
            }
            legendRow(.done, "Erreicht", "Kalorienziel ±10 % getroffen · trainiert")
            legendRow(.partial, "Eingetragen", "Essen getrackt, Ziel aber verfehlt")
            legendRow(.open, "Heute noch offen", "Noch nichts eingetragen bzw. Training geplant")
            legendRow(.missed, "Verpasst", "Nichts eingetragen · geplantes Training ausgelassen")
        }
    }

    private func legendKey(_ color: Color, _ title: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(title).font(.subheadline.weight(.bold))
        }
    }

    private func legendRow(_ mark: DayMark, _ title: String, _ detail: String) -> some View {
        HStack(spacing: 12) {
            HStack(spacing: 4) {
                DayDot(mark: mark, color: Theme.accent, size: 11)
                DayDot(mark: mark, color: Theme.training, size: 11)
            }
            .frame(width: 30)
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func summary(_ days: [CalendarDay]) -> some View {
        let past = days.filter { !$0.isFuture }
        let reached = past.filter { $0.food == .done }.count
        let tracked = past.filter { $0.food == .done || $0.food == .partial }.count
        let trained = past.filter { $0.training == .done }.count
        let skipped = past.filter { $0.training == .missed }.count
        return Card {
            SectionLabel("Dieser Monat")
            Text("Essen an \(tracked) von \(past.count) Tagen eingetragen, \(reached)× im Ziel.")
                .font(.subheadline)
            Text(skipped == 0 ? "\(trained) Trainings – kein geplantes ausgelassen." : "\(trained) Trainings, \(skipped) geplante ausgelassen.")
                .font(.subheadline)
        }
    }
}

/// One day: number (today ringed in orange) and two dots underneath.
struct CalendarDayCell: View {
    let day: CalendarDay
    let isSelected: Bool

    var body: some View {
        VStack(spacing: 5) {
            Text("\(Calendar.current.component(.day, from: day.date))")
                .font(.subheadline.weight(day.isToday ? .black : .bold))
                .monospacedDigit()
                .foregroundStyle(day.isFuture ? Color.secondary.opacity(0.5) : (day.isToday ? Theme.accent : Color.primary))
                .frame(width: 30, height: 30)
                .background { if day.isToday { Circle().strokeBorder(Theme.accent, lineWidth: 2) } }
            HStack(spacing: 4) {
                DayDot(mark: day.food, color: Theme.accent)
                DayDot(mark: day.training, color: Theme.training)
            }
            .frame(height: 9)
        }
        .frame(maxWidth: .infinity, minHeight: 54)
        .background(isSelected ? Theme.accentSoft : .clear, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(DateText.dayWithWeekday(day.date))
        .accessibilityValue(day.isFuture ? "Zukunft" : "\(Self.foodText(day.food)), \(Self.trainingText(day.training))")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    static func foodText(_ mark: DayMark) -> String {
        switch mark {
        case .done: "Essen im Ziel"
        case .partial: "Essen eingetragen, Ziel verfehlt"
        case .open: "Essen heute noch offen"
        case .missed: "Nichts eingetragen"
        case .none: "Essen –"
        }
    }

    static func trainingText(_ mark: DayMark) -> String {
        switch mark {
        case .done: "trainiert"
        case .open: "Training heute geplant"
        case .missed: "geplantes Training ausgelassen"
        case .partial, .none: "kein Training geplant"
        }
    }
}

/// Filled = done, half = tracked but missed the goal, hollow = open today, faint = missed.
struct DayDot: View {
    let mark: DayMark
    let color: Color
    var size: CGFloat = 9

    var body: some View {
        ZStack {
            switch mark {
            case .done:
                Circle().fill(color)
            case .partial:
                Circle().fill(color)
                    .mask(alignment: .bottom) { Rectangle().frame(height: size / 2) }
                Circle().strokeBorder(color, lineWidth: 1.5)
            case .open:
                Circle().strokeBorder(color, lineWidth: 1.8)
            case .missed:
                Circle().strokeBorder(color.opacity(0.3), lineWidth: 1.5)
            case .none:
                Color.clear
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

/// Details for a tapped day: calories vs. that day's goal and the workout.
private struct DayDetailCard: View {
    let day: CalendarDay
    @Environment(SessionServices.self) private var session

    var body: some View {
        let totals = session.nutrition.dailyTotals(on: day.date)
        let goal = session.energyGoal(on: day.date)
        let workouts = session.workoutRepository.completedWorkouts()
            .filter { Calendar.current.isDate($0.startedAt, inSameDayAs: day.date) }

        Card {
            HStack {
                SectionLabel(DateText.relativeDay(day.date))
                Spacer()
                Text(DateText.dayWithWeekday(day.date)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            }
            HStack(spacing: 10) {
                DayDot(mark: day.food, color: Theme.accent, size: 12)
                if totals.entryCount == 0 {
                    Text("Nichts eingetragen").font(.subheadline)
                } else {
                    Text("\(Int(totals.calories.rounded()).formatted()) von \(goal.calories.formatted()) kcal · \(Int(totals.protein.rounded())) g Eiweiß")
                        .font(.subheadline).monospacedDigit()
                }
            }
            HStack(spacing: 10) {
                DayDot(mark: day.training == .none ? .missed : day.training, color: Theme.training, size: 12)
                if workouts.isEmpty {
                    Text(day.training == .missed ? "Geplantes Training ausgelassen" : (day.training == .open ? "Training heute geplant" : "Ruhetag"))
                        .font(.subheadline)
                } else {
                    Text(workouts.map { "\($0.focus.displayName) · \(DateText.duration(TimeInterval($0.durationSeconds ?? Int($0.elapsed()))))" }
                        .joined(separator: ", "))
                        .font(.subheadline)
                }
            }
        }
    }
}
