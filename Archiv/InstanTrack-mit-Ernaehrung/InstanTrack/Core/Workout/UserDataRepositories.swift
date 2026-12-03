import Foundation
import InstanTrackKit

/// Food logging. Values are computed from known per-100 g data only.
@MainActor
protocol NutritionRepository: AnyObject {
    func entries(on day: Date) -> [FoodEntry]
    func recentProducts(limit: Int) -> [FoodProduct]
    func product(barcode: String) -> FoodProduct?
    func products(matching query: String) -> [FoodProduct]
    @discardableResult func saveProduct(_ product: FoodProduct) -> FoodProduct
    @discardableResult func addEntry(product: FoodProduct, amount: Double, unit: String, at date: Date) -> FoodEntry
    @discardableResult func addQuickEntry(name: String, values: NutritionValues, at date: Date) -> FoodEntry
    func deleteEntry(_ entry: FoodEntry)
    func dailyTotals(on day: Date) -> NutritionTotals
    /// Recent foods with the amount eaten last time – for 1-tap re-logging.
    func recentFoods(limit: Int) -> [RecentFood]
    /// Logs a recent food again with the same amount. Local write only.
    @discardableResult func relog(_ food: RecentFood, at date: Date) -> FoodEntry
    /// Days with at least one food entry (for the food streak).
    func loggedDays(since date: Date) -> [Date]
    /// Calories and number of entries per start-of-day (for the activity calendar).
    func daySummaries(since date: Date) -> [Date: (calories: Double, entries: Int)]
}

/// A food eaten before, with the last amount.
struct RecentFood: Identifiable, Hashable {
    var product: FoodProduct
    var amount: Double
    var unit: String
    var id: UUID { product.id }

    var calories: Double? {
        NutritionCalculator.values(per100g: product.per100g, amount: amount).calories
    }
}

@MainActor
final class LocalNutritionRepository: NutritionRepository {
    let store: LocalStore

    init(store: LocalStore) {
        self.store = store
    }

    func entries(on day: Date) -> [FoodEntry] {
        let start = Calendar.current.startOfDay(for: day)
        let end = Calendar.current.date(byAdding: .day, value: 1, to: start) ?? day
        return store.recent(FoodEntry.self, since: start).filter { $0.consumedAt < end }
    }

    /// Recently used products first – the fastest path for repeat foods.
    func recentProducts(limit: Int = 12) -> [FoodProduct] {
        let products = Dictionary(store.all(FoodProduct.self).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<UUID>()
        let recentIds = store.all(FoodEntry.self)
            .sorted { $0.consumedAt > $1.consumedAt }
            .compactMap(\.foodProductId)
            .filter { seen.insert($0).inserted }
        return recentIds.compactMap { products[$0] }.prefix(limit).map { $0 }
    }

    func product(barcode: String) -> FoodProduct? {
        store.all(FoodProduct.self).first { $0.barcode == barcode }
    }

    func products(matching query: String) -> [FoodProduct] {
        let q = query.lowercased()
        return store.all(FoodProduct.self).filter {
            $0.name.lowercased().contains(q) || ($0.brand?.lowercased().contains(q) ?? false)
        }
    }

    @discardableResult
    func saveProduct(_ product: FoodProduct) -> FoodProduct {
        var product = product
        product.userId = store.userId
        return store.save(product)
    }

    @discardableResult
    func addEntry(product: FoodProduct, amount: Double, unit: String, at date: Date = .now) -> FoodEntry {
        let values = NutritionCalculator.values(per100g: product.per100g, amount: amount)
        let name = [product.brand, product.name].compactMap { $0 }.joined(separator: " · ")
        return store.save(FoodEntry(
            userId: store.userId, foodProductId: product.id, name: name.isEmpty ? product.name : name,
            amount: amount, unit: unit, values: values, consumedAt: date
        ))
    }

    @discardableResult
    func addQuickEntry(name: String, values: NutritionValues, at date: Date = .now) -> FoodEntry {
        store.save(FoodEntry(
            userId: store.userId, name: name.isEmpty ? "Schnell eingetragen" : name, amount: 1, unit: "Portion",
            values: values, consumedAt: date
        ))
    }

    func deleteEntry(_ entry: FoodEntry) { store.softDelete(entry) }

    func dailyTotals(on day: Date) -> NutritionTotals {
        NutritionCalculator.calculateDailyNutrition(entries: entries(on: day), on: day)
    }

    func recentFoods(limit: Int = 8) -> [RecentFood] {
        let products = Dictionary(store.all(FoodProduct.self).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<UUID>()
        return store.all(FoodEntry.self)
            .sorted { $0.consumedAt > $1.consumedAt }
            .compactMap { entry -> RecentFood? in
                guard let id = entry.foodProductId, let product = products[id], seen.insert(id).inserted else { return nil }
                return RecentFood(product: product, amount: entry.amount, unit: entry.unit)
            }
            .prefix(limit)
            .map { $0 }
    }

    @discardableResult
    func relog(_ food: RecentFood, at date: Date = .now) -> FoodEntry {
        addEntry(product: food.product, amount: food.amount, unit: food.unit, at: date)
    }

    func loggedDays(since date: Date) -> [Date] {
        store.recent(FoodEntry.self, since: date).map(\.consumedAt)
    }

    func daySummaries(since date: Date) -> [Date: (calories: Double, entries: Int)] {
        let calendar = Calendar.current
        var result: [Date: (calories: Double, entries: Int)] = [:]
        for entry in store.recent(FoodEntry.self, since: calendar.startOfDay(for: date)) {
            let day = calendar.startOfDay(for: entry.consumedAt)
            let current = result[day] ?? (0, 0)
            result[day] = (current.calories + (entry.calories ?? 0), current.entries + 1)
        }
        return result
    }
}

/// Profile and manually logged body weight.
@MainActor
final class ProfileRepository {
    let store: LocalStore

    init(store: LocalStore) {
        self.store = store
    }

    func profile() -> UserProfile {
        store.value(UserProfile.self, id: store.userId) ?? UserProfile(id: store.userId, createdAt: .now, updatedAt: .distantPast)
    }

    /// Ensures a local profile exists without overwriting a newer server one.
    func ensureProfile(email: String?) {
        guard store.value(UserProfile.self, id: store.userId) == nil else { return }
        store.save(UserProfile(id: store.userId, email: email))
    }

    @discardableResult
    func save(_ profile: UserProfile) -> UserProfile { store.save(profile) }

    func bodyWeights() -> [BodyWeightEntry] { store.all(BodyWeightEntry.self) }

    @discardableResult
    func logBodyWeight(_ kg: Double, at date: Date = .now) -> BodyWeightEntry {
        store.save(BodyWeightEntry(userId: store.userId, weightKg: kg, measuredAt: date))
    }

    func deleteBodyWeight(_ entry: BodyWeightEntry) { store.softDelete(entry) }

    func customExercise(name: String, muscleGroup: MuscleGroup, equipment: Equipment) -> CustomExercise {
        store.save(CustomExercise(userId: store.userId, name: name, muscleGroup: muscleGroup, equipment: equipment))
    }
}

/// Training plans (one per location; the most recently used active plan is "current").
@MainActor
final class PlanRepository {
    let store: LocalStore

    init(store: LocalStore) {
        self.store = store
    }

    func plans() -> [TrainingPlan] {
        store.all(TrainingPlan.self).sorted { $0.updatedAt > $1.updatedAt }
    }

    func currentPlan(location: TrainingLocation? = nil) -> TrainingPlan? {
        let candidates = plans().filter(\.isActive)
        if let location { return candidates.first { $0.location == location } }
        return candidates.first
    }

    /// Saves a plan; an active plan replaces the previous active plan of the same location.
    @discardableResult
    func save(_ plan: TrainingPlan) -> TrainingPlan {
        if plan.isActive {
            for var other in plans() where other.id != plan.id && other.isActive && other.location == plan.location {
                other.isActive = false
                store.save(other)
            }
        }
        return store.save(plan)
    }

    func delete(_ plan: TrainingPlan) { store.softDelete(plan) }

    /// Marks a plan as used (it becomes the current plan shown first).
    func touch(_ plan: TrainingPlan) { store.save(plan) }
}

/// Bio-age answers stay on this device only (lifestyle/health information).
@MainActor
struct BioAgeStore {
    let userId: UUID
    var defaults: UserDefaults = .standard

    private var key: String { "bioage.answers.\(userId)" }

    func load() -> BioAgeAnswers? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(BioAgeAnswers.self, from: $0) }
    }

    func save(_ answers: BioAgeAnswers) {
        if let data = try? JSONEncoder().encode(answers) { defaults.set(data, forKey: key) }
    }
}
