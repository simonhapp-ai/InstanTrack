import SwiftData
import XCTest
@testable import InstanTrack
import InstanTrackKit

/// Calories follow the desired weight, steps (Health or typed) and logged training; the month
/// calendar shows food (orange) and training (blue) per day.
@MainActor
final class EnergyIntegrationTests: XCTestCase {
    private var health = MockHealthDataService()

    private func makeSession() throws -> SessionServices {
        let container = try PersistenceController.makeContainer(inMemory: true)
        health = MockHealthDataService()
        let session = SessionServices(
            user: AuthUser(id: UUID(), email: nil, isLocalOnly: true), context: ModelContext(container), supabase: nil,
            configuration: .preview, analytics: LocalProductAnalytics(), liveActivity: NoopLiveActivityController(),
            widgetPublisher: NoopWidgetSnapshotPublisher(), health: health,
            foodLookup: OpenFoodFactsClient(), defaults: isolatedDefaults()
        )
        session.updateProfile { profile in
            profile.sex = .male
            profile.birthYear = Calendar.current.component(.year, from: .now) - 30
            profile.heightCm = 180
            profile.targetWeightKg = 75
        }
        session.logBodyWeight(80)
        return session
    }

    private func finishedWorkout(_ session: SessionServices, on start: Date, minutes: Int) {
        session.workoutRepository.save(WorkoutSession(
            userId: session.user.id, startedAt: start, endedAt: start.addingTimeInterval(TimeInterval(minutes * 60)),
            durationSeconds: minutes * 60, focus: .push
        ))
    }

    func testGoalComesFromDesiredWeightAndGrowsWithStepsAndTraining() throws {
        let session = try makeSession()
        let rest = session.energyGoal()
        XCTAssertFalse(rest.isManual)
        XCTAssertEqual(rest.targets.direction, .lose)
        XCTAssertEqual(rest.protein, 176, "2.2 g/kg while losing")
        XCTAssertNotNil(rest.targets.weeksToTarget)

        session.energy.setManualSteps(12_000)
        let walked = session.energyGoal()
        XCTAssertGreaterThan(walked.calories, rest.calories, "more steps → more food")
        XCTAssertEqual(session.energy.steps(on: .now)?.source, .manual)

        // Today, whatever the time (right after midnight "2 h ago" would be yesterday).
        finishedWorkout(session, on: Calendar.current.startOfDay(for: .now).addingTimeInterval(60), minutes: 60)
        XCTAssertEqual(session.trainingMinutes(on: .now), 60, accuracy: 0.1)
        XCTAssertGreaterThan(session.energyGoal().calories, walked.calories, "training → more food")

        session.energy.setExtraMinutes(30)
        XCTAssertGreaterThan(session.energyGoal().targets.trainingKcal, 300)
    }

    func testHealthStepsAreUsedUntilTheUserTypesTheirOwn() async throws {
        let session = try makeSession()
        try await health.requestAuthorization()
        await session.energy.refreshHealthSteps(from: health)
        XCTAssertEqual(session.energy.steps(on: .now)?.value, 8_432)
        XCTAssertEqual(session.energy.steps(on: .now)?.source, .health)

        session.energy.setManualSteps(5_000)
        XCTAssertEqual(session.energy.steps(on: .now)?.value, 5_000)
        session.energy.setManualSteps(nil)
        XCTAssertEqual(session.energy.steps(on: .now)?.source, .health, "back to Apple Health")
    }

    func testOwnNumbersFromTheProfileWin() throws {
        let session = try makeSession()
        session.updateProfile { $0.calorieTarget = 2_500; $0.proteinTarget = 160 }
        let goal = session.energyGoal()
        XCTAssertTrue(goal.isManual)
        XCTAssertEqual(goal.calories, 2_500)
        XCTAssertEqual(goal.protein, 160)
        XCTAssertGreaterThan(goal.fat, 0)
        XCTAssertEqual(Double(goal.protein * 4 + goal.carbs * 4 + goal.fat * 9), 2_500, accuracy: 15)
    }

    func testAForgottenTimerDoesNotTurnIntoThousandsOfCalories() {
        let start = Calendar.current.startOfDay(for: .now).addingTimeInterval(8 * 3_600)
        let workout = WorkoutSession(userId: UUID(), startedAt: start, endedAt: start.addingTimeInterval(10 * 3_600),
                                     durationSeconds: 10 * 3_600, focus: .legs)
        XCTAssertEqual(EnergyService.trainingMinutesByDay([workout])[Calendar.current.startOfDay(for: start)], 180)
    }

    func testCalendarShowsFoodAndTrainingPerDay() throws {
        let session = try makeSession()
        let calendar = Calendar.current
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 12))!
        func day(_ number: Int, hour: Int = 12) -> Date {
            calendar.date(from: DateComponents(year: 2026, month: 11, day: number, hour: hour))!
        }

        // 19th: trained 60 min and ate right at that day's goal → both filled.
        finishedWorkout(session, on: day(19, hour: 7), minutes: 60)
        let goal19 = session.energyGoal(on: day(19)).calories
        session.nutrition.addQuickEntry(name: "Tag", values: NutritionValues(calories: Double(goal19), protein: 150, carbs: 200, fat: 60), at: day(19))
        // 18th: logged, but far below the goal → tracked, not reached.
        session.nutrition.addQuickEntry(name: "Snack", values: NutritionValues(calories: 500, protein: 20, carbs: 60, fat: 15), at: day(18))

        let days = session.activityCalendar(month: now, now: now)
        XCTAssertEqual(days.count, 30)
        let byDay = Dictionary(uniqueKeysWithValues: days.map { (calendar.component(.day, from: $0.date), $0) })
        XCTAssertEqual(byDay[19]?.food, .done)
        XCTAssertEqual(byDay[19]?.training, .done)
        XCTAssertEqual(byDay[18]?.food, .partial)
        XCTAssertEqual(byDay[17]?.food, .missed)
        XCTAssertEqual(byDay[20]?.food, .open, "today, nothing eaten yet → hollow")
        XCTAssertEqual(byDay[21]?.food, DayMark.none, "future")
        XCTAssertTrue(byDay[20]?.isToday == true)
    }
}
