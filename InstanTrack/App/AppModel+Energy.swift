import Foundation
import InstanTrackKit

/// The flexible daily goal: base goal (body + everyday life) + steps + sport of that day.
extension AppModel {
    /// False for people from before the flexible goal until they answered the everyday question –
    /// their old goal already includes sport, adding it again would be wrong.
    var hasFlexibleGoal: Bool { data.profile?.everyday != nil }

    func budget(on day: LocalDay) -> EnergyBudget {
        guard let profile = data.profile, hasFlexibleGoal else { return EnergyBudget(base: data.goals) }
        return EnergyBudget(base: data.goals, profile: profile, manual: loggedActivities(on: day), movement: movement[day.description],
                            estimatesSteps: !countsSteps(around: day))
    }

    /// iOS never says whether reading Health was allowed. No steps for a whole week means: we get none, so they are estimated.
    func countsSteps(around day: LocalDay) -> Bool {
        guard !movement.isEmpty else { return false }
        return (-Self.settleAfterDays...Self.settleAfterDays).contains { offset in
            (movement[day.adding(days: offset, calendar: calendar).description]?.steps ?? 0) > 0
        }
    }

    func goals(on day: LocalDay) -> DailyGoals { budget(on: day).goals }

    /// Sport logged by hand plus the workouts from Apple Health.
    func activities(on day: LocalDay) -> [Activity] {
        EnergyBudget.activities(manual: loggedActivities(on: day), movement: movement[day.description])
    }

    func steps(on day: LocalDay) -> Double? { movement[day.description]?.steps }

    /// Reads today (and `days` before it) from Apple Health. Days without any data keep what is known.
    func refreshMovement(days: Int = 0, from start: LocalDay? = nil) async {
        guard let readMovement else { return }
        let start = start ?? today
        var updated = movement
        for offset in 0...max(0, days) {
            let day = start.adding(days: -offset, calendar: calendar)
            if let value = await readMovement(day.date(calendar: calendar)) { updated[day.description] = value }
        }
        if updated != movement {
            movement = updated
            movementStore?.save(updated)
        }
        if days >= Self.settleAfterDays { settlePastDays(before: today.adding(days: -Self.settleAfterDays, calendar: calendar)) }
    }

    /// After a week Health brings nothing new. The result of a day is then fixed: movement is not in the backup,
    /// so on a new iPhone an old day would otherwise be judged without its steps.
    static let settleAfterDays = 7

    private func settlePastDays(before limit: LocalDay) {
        guard hasFlexibleGoal else { return }
        let open = loggedDays.filter { $0 < limit && data.settledDays[$0.description] == nil }
        guard !open.isEmpty else { return }
        let results = open.map { ($0.description, goalMet(on: $0)) }
        mutate { data in for (key, met) in results { data.settledDays[key] = met } }
    }
}
