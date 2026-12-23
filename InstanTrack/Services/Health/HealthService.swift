import Foundation
import HealthKit
import InstanTrackKit

/// Apple Health: reads steps, active energy and workouts for the diary. Nothing is written, nothing leaves the device.
@MainActor
final class HealthService {
    static let shared = HealthService()
    private let store = HKHealthStore()

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    private var readTypes: Set<HKObjectType> {
        [HKQuantityType(.stepCount), HKQuantityType(.activeEnergyBurned), HKObjectType.workoutType()]
    }

    func requestAuthorization() async -> Bool {
        guard isAvailable else { return false }
        do {
            try await store.requestAuthorization(toShare: [], read: readTypes)
            return true
        } catch { return false }
    }

    private func dayInterval(_ date: Date, _ calendar: Calendar) -> DateInterval {
        let start = calendar.startOfDay(for: date)
        return DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400))
    }

    private func sum(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, from start: Date, to end: Date) async -> Double? {
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let descriptor = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(identifier), predicate: predicate),
                                                     options: .cumulativeSum)
        guard let result = try? await descriptor.result(for: store) else { return nil }
        return result.sumQuantity()?.doubleValue(for: unit)
    }

    /// Steps and workouts of a day (`weightKg` only for workouts without measured energy); nil when Health has nothing (or may not be read – iOS does not tell which).
    func movement(on date: Date, weightKg: Double, calendar: Calendar = .current) async -> DayMovement? {
        guard isAvailable else { return nil }
        let day = dayInterval(date, calendar)
        async let allSteps = sum(.stepCount, unit: .count(), from: day.start, to: day.end)
        let samples = await workouts(in: day)
        var movement = DayMovement(steps: await allSteps ?? 0)
        for sample in samples {
            let minutes = max(1, Int((sample.duration / 60).rounded()))
            let kind = ActivityKind(sample.workoutActivityType)
            let measured = sample.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
            let kcal = measured.flatMap { $0 > 0 ? $0.rounded() : nil }
            movement.workouts.append(Activity(id: sample.uuid, date: sample.startDate, kind: kind, minutes: minutes,
                                              kcal: kcal ?? Activity.estimatedKcal(kind: kind, minutes: minutes, weightKg: weightKg),
                                              kcalIsEstimate: kcal == nil, source: .appleHealth))
            movement.workoutSteps += await sum(.stepCount, unit: .count(), from: sample.startDate, to: sample.endDate) ?? 0
        }
        return movement.steps == 0 && movement.workouts.isEmpty ? nil : movement
    }

    private func workouts(in day: DateInterval) async -> [HKWorkout] {
        // Counted on the day they started, so a workout over midnight is not in two days.
        let predicate = HKQuery.predicateForSamples(withStart: day.start, end: day.end, options: .strictStartDate)
        let descriptor = HKSampleQueryDescriptor(predicates: [.workout(predicate)], sortDescriptors: [SortDescriptor(\.startDate)])
        return (try? await descriptor.result(for: store)) ?? []
    }
}

extension ActivityKind {
    init(_ type: HKWorkoutActivityType) {
        self = switch type {
        case .walking, .hiking: .walking
        case .running: .running
        case .cycling: .cycling
        case .traditionalStrengthTraining, .functionalStrengthTraining, .coreTraining: .strength
        case .swimming: .swimming
        case .highIntensityIntervalTraining, .crossTraining: .hiit
        case .yoga, .pilates, .flexibility: .yoga
        case .soccer: .football
        default: .other
        }
    }
}
