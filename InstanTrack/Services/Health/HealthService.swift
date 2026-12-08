import Foundation
import HealthKit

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

    func sum(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit, on date: Date, calendar: Calendar = .current) async -> Double? {
        guard isAvailable else { return nil }
        let start = calendar.startOfDay(for: date)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? date
        let predicate = HKQuery.predicateForSamples(withStart: start, end: end)
        let descriptor = HKStatisticsQueryDescriptor(predicate: .quantitySample(type: HKQuantityType(identifier), predicate: predicate),
                                                     options: .cumulativeSum)
        guard let result = try? await descriptor.result(for: store) else { return nil }
        return result.sumQuantity()?.doubleValue(for: unit)
    }

    func steps(on date: Date) async -> Double? { await sum(.stepCount, unit: .count(), on: date) }
    func activeEnergy(on date: Date) async -> Double? { await sum(.activeEnergyBurned, unit: .kilocalorie(), on: date) }
}
