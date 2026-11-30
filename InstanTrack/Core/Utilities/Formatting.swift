import Foundation
import InstanTrackKit

/// User-facing formatting that depends on the preferred unit.
struct WeightDisplay: Equatable {
    var unit: WeightUnit

    func text(_ kg: Double) -> String { SetFormatter.weight(kg, unit: unit) }
    func withUnit(_ kg: Double) -> String { "\(text(kg)) \(unit.symbol)" }

    /// Body weight and averages: one decimal is precise enough.
    func bodyWeight(_ kg: Double) -> String {
        "\(unit.fromKilograms(kg).formatted(.number.precision(.fractionLength(1)))) \(unit.symbol)"
    }

    /// Weight per hand label for dumbbell exercises.
    func load(_ kg: Double, exercise: ExerciseDefinition) -> String {
        switch exercise.loadType {
        case .perHand: "\(withUnit(kg)) / hand"
        case .bodyweight where kg == 0: "Body weight"
        case .bodyweight: "+\(withUnit(kg))"
        case .assistance: "\(withUnit(kg)) assist"
        case .total: withUnit(kg)
        }
    }

    func set(_ set: LoggedSet, exercise: ExerciseDefinition) -> String {
        SetFormatter.set(set, exercise: exercise, unit: unit)
    }

    /// Step for +/- quick actions in kg. In pounds, steps snap to 5 lb / 2.5 lb.
    func step(for exercise: ExerciseDefinition) -> Double {
        guard exercise.incrementKg > 0 else { return 0 }
        switch unit {
        case .kg: return exercise.incrementKg
        case .lb: return unit.toKilograms(exercise.incrementKg >= 2.5 ? 5 : 2.5)
        }
    }

    func stepLabel(for exercise: ExerciseDefinition) -> String {
        switch unit {
        case .kg: SetFormatter.weight(exercise.incrementKg)
        case .lb: exercise.incrementKg >= 2.5 ? "5" : "2.5"
        }
    }

    /// Parses user input in the display unit and returns kilograms.
    func kilograms(from text: String) -> Double? {
        guard let value = Double(text.replacingOccurrences(of: ",", with: ".")), value >= 0, value < 2000 else {
            return nil
        }
        return unit.toKilograms(value)
    }
}

enum DateText {
    static func day(_ date: Date) -> String {
        date.formatted(.dateTime.day().month(.abbreviated))
    }

    static func dayWithWeekday(_ date: Date) -> String {
        date.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated))
    }

    static func relativeDay(_ date: Date, now: Date = .now, calendar: Calendar = .current) -> String {
        if calendar.isDateInToday(date) { return "Today" }
        if calendar.isDateInYesterday(date) { return "Yesterday" }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        if days < 7 { return date.formatted(.dateTime.weekday(.wide)) }
        return day(date)
    }

    static func duration(_ interval: TimeInterval) -> String {
        let minutes = Int(interval / 60)
        if minutes < 60 { return "\(minutes) min" }
        return "\(minutes / 60) h \(minutes % 60) min"
    }

    static func clock(_ interval: TimeInterval) -> String {
        let total = max(0, Int(interval))
        let hours = total / 3600, minutes = (total % 3600) / 60, seconds = total % 60
        return hours > 0
            ? String(format: "%d:%02d:%02d", hours, minutes, seconds)
            : String(format: "%d:%02d", minutes, seconds)
    }

    static func greeting(now: Date = .now, calendar: Calendar = .current) -> String {
        switch calendar.component(.hour, from: now) {
        case 5..<12: "Good morning"
        case 12..<18: "Good afternoon"
        default: "Good evening"
        }
    }
}

extension Double {
    var roundedText: String { Int(self.rounded()).formatted() }
}
