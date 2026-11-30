import Foundation
import InstanTrackKit
#if canImport(HealthKit)
import HealthKit
#endif

/// Health context shown next to training. Read-only, on-device only:
/// HealthKit values are never uploaded, never used for analytics or advertising.
@MainActor
protocol HealthDataService: AnyObject {
    var isAvailable: Bool { get }
    var hasRequestedAuthorization: Bool { get }
    func requestAuthorization() async throws
    func todaySteps() async -> Double?
    func todayActiveEnergy() async -> Double?
    func bodyMass(days: Int) async -> [WeightPoint]
}

@MainActor
final class HealthKitService: HealthDataService {
    private static let requestedKey = "health.authorizationRequested"
    private let defaults: UserDefaults
    #if canImport(HealthKit)
    private let store = HKHealthStore()
    #endif

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var isAvailable: Bool {
        #if canImport(HealthKit)
        HKHealthStore.isHealthDataAvailable()
        #else
        false
        #endif
    }

    var hasRequestedAuthorization: Bool { defaults.bool(forKey: Self.requestedKey) }

    func requestAuthorization() async throws {
        #if canImport(HealthKit)
        guard isAvailable else { return }
        let types: Set<HKObjectType> = [
            HKQuantityType(.stepCount),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.bodyMass),
        ]
        try await store.requestAuthorization(toShare: [], read: types)
        defaults.set(true, forKey: Self.requestedKey)
        #endif
    }

    func todaySteps() async -> Double? {
        await todaySum(.stepCount, unit: .count())
    }

    func todayActiveEnergy() async -> Double? {
        await todaySum(.activeEnergyBurned, unit: .kilocalorie())
    }

    func bodyMass(days: Int) async -> [WeightPoint] {
        #if canImport(HealthKit)
        guard isAvailable, hasRequestedAuthorization else { return [] }
        let start = Calendar.current.date(byAdding: .day, value: -days, to: .now) ?? .now
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: HKQuantityType(.bodyMass),
                                         predicate: HKQuery.predicateForSamples(withStart: start, end: nil))],
            sortDescriptors: [SortDescriptor(\.startDate, order: .forward)]
        )
        do {
            return try await descriptor.result(for: store).map {
                WeightPoint(date: $0.startDate, value: $0.quantity.doubleValue(for: .gramUnit(with: .kilo)))
            }
        } catch {
            AppLog.health.info("Body mass not available")
            return []
        }
        #else
        return []
        #endif
    }

    #if canImport(HealthKit)
    private func todaySum(_ identifier: HKQuantityTypeIdentifier, unit: HKUnit) async -> Double? {
        guard isAvailable, hasRequestedAuthorization else { return nil }
        let start = Calendar.current.startOfDay(for: .now)
        let descriptor = HKStatisticsQueryDescriptor(
            predicate: .quantitySample(type: HKQuantityType(identifier),
                                       predicate: HKQuery.predicateForSamples(withStart: start, end: nil)),
            options: .cumulativeSum
        )
        do {
            return try await descriptor.result(for: store)?.sumQuantity()?.doubleValue(for: unit)
        } catch {
            // No permission or no data: HealthKit doesn't tell us which, by design.
            return nil
        }
    }
    #else
    private func todaySum(_ identifier: String, unit: Any) async -> Double? { nil }
    #endif
}

/// Previews / tests / devices without HealthKit.
@MainActor
final class MockHealthDataService: HealthDataService {
    var isAvailable: Bool = true
    var hasRequestedAuthorization: Bool = false
    var steps: Double? = 8_432
    var energy: Double? = 512
    var weights: [WeightPoint] = []

    func requestAuthorization() async throws { hasRequestedAuthorization = true }
    func todaySteps() async -> Double? { hasRequestedAuthorization ? steps : nil }
    func todayActiveEnergy() async -> Double? { hasRequestedAuthorization ? energy : nil }
    func bodyMass(days: Int) async -> [WeightPoint] { hasRequestedAuthorization ? weights : [] }
}
