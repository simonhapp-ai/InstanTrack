import XCTest
@testable import InstanTrackKit

final class ConversionTests: XCTestCase {
    let rules = ExerciseLibrary.conversionRules

    func testBarbellToDumbbellConversionMatchesSpec() throws {
        // 80 kg barbell → ~60 kg total → 30 kg per hand.
        let factor = try XCTUnwrap(ConversionEngine.factor(from: Fixtures.bench, to: Fixtures.dbBench, rules: rules))
        XCTAssertEqual(factor.value, 0.75)
        XCTAssertEqual(factor.origin, .rule)
        XCTAssertEqual(ConversionEngine.convertWeight(80, from: Fixtures.bench, to: Fixtures.dbBench, factor: factor.value), 30)
        // Acceptance flow: today's 82.5 kg bench → 30 kg / hand (rounded down to the 2 kg step).
        XCTAssertEqual(ConversionEngine.convertWeight(82.5, from: Fixtures.bench, to: Fixtures.dbBench, factor: factor.value), 30)
    }

    func testInverseRuleIsUsedForReverseDirection() throws {
        let factor = try XCTUnwrap(ConversionEngine.factor(from: Fixtures.dbBench, to: Fixtures.bench, rules: rules))
        XCTAssertEqual(factor.origin, .inverseRule)
        XCTAssertEqual(factor.value, 1 / 0.75, accuracy: 0.0001)
        XCTAssertEqual(ConversionEngine.convertWeight(30, from: Fixtures.dbBench, to: Fixtures.bench, factor: factor.value), 80)
    }

    func testConversionGroupFallback() throws {
        let cableRow = ExerciseLibrary.exercise(named: "Seated Cable Row")!
        let chestSupported = ExerciseLibrary.exercise(named: "Chest Supported Row")!
        let factor = try XCTUnwrap(ConversionEngine.factor(from: cableRow, to: chestSupported, rules: rules))
        XCTAssertEqual(factor.origin, .conversionGroup)
        XCTAssertEqual(factor.value, 0.9, accuracy: 0.0001)
        XCTAssertLessThan(factor.confidence, 0.5)
    }

    func testNoConversionAcrossUnrelatedExercises() {
        XCTAssertNil(ConversionEngine.factor(from: Fixtures.bench, to: Fixtures.legPress, rules: rules))
        XCTAssertNil(ConversionEngine.factor(from: Fixtures.bench, to: Fixtures.assistedPullUp, rules: rules))
    }

    func testOwnHistoryAlwaysWinsOverConversion() {
        let ownHistory = Fixtures.performance(Fixtures.dbBench, [(32, 10)], day: 5)
        let suggestion = ConversionEngine.suggestStart(
            for: Fixtures.dbBench, switchingFrom: Fixtures.bench,
            sourceSet: LoggedSet(setNumber: 1, weight: 82.5, reps: 10),
            targetLastPerformance: ownHistory, rules: rules
        )
        XCTAssertFalse(suggestion.isEstimate)
        guard case .ownHistory = suggestion.basis else { return XCTFail("Expected own history") }
        XCTAssertEqual(suggestion.weight, 34) // 32 × 10 reached target → +2 kg
    }

    func testConversionIsMarkedAsEstimateAndKeepsSourceUntouched() throws {
        let sourceSet = LoggedSet(setNumber: 2, weight: 82.5, reps: 10)
        let suggestion = ConversionEngine.suggestStart(
            for: Fixtures.dbBench, switchingFrom: Fixtures.bench, sourceSet: sourceSet,
            targetLastPerformance: nil, rules: rules
        )
        XCTAssertTrue(suggestion.isEstimate)
        XCTAssertEqual(suggestion.weight, 30)
        XCTAssertEqual(suggestion.reps, 10)
        XCTAssertEqual(sourceSet.weight, 82.5, "Source data must stay unchanged")
        guard case .conversion(let sourceId, let usedSet, let factor) = suggestion.basis else {
            return XCTFail("Expected conversion")
        }
        XCTAssertEqual(sourceId, Fixtures.bench.id)
        XCTAssertEqual(usedSet, sourceSet)
        XCTAssertEqual(factor.value, 0.75)
    }

    func testNoSuggestionWithoutSourceOrHistory() {
        let suggestion = ConversionEngine.suggestStart(
            for: Fixtures.dbBench, switchingFrom: nil, sourceSet: nil, targetLastPerformance: nil, rules: rules
        )
        XCTAssertNil(suggestion.weight)
        XCTAssertEqual(suggestion.basis, .none)
    }

    func testPersonalLearningAdjustsFactorAfterEnoughSamples() throws {
        let userId = UUID()
        let sourceSet = LoggedSet(setNumber: 1, weight: 80, reps: 10)
        // User picks 26 kg / hand instead of the suggested 30.
        let observed = try XCTUnwrap(ConversionEngine.observedFactor(
            sourceSet: sourceSet, source: Fixtures.bench, chosenWeight: 26, target: Fixtures.dbBench
        ))
        XCTAssertEqual(observed, 0.65, accuracy: 0.0001)

        let first = ConversionEngine.updatedPreference(
            existing: nil, userId: userId, source: Fixtures.bench.id, target: Fixtures.dbBench.id, observedFactor: observed
        )
        // One sample is not enough to change suggestions.
        let unchanged = try XCTUnwrap(ConversionEngine.factor(from: Fixtures.bench, to: Fixtures.dbBench, rules: rules, personal: first))
        XCTAssertEqual(unchanged.value, 0.75)

        let second = ConversionEngine.updatedPreference(
            existing: first, userId: userId, source: Fixtures.bench.id, target: Fixtures.dbBench.id, observedFactor: observed
        )
        XCTAssertEqual(second.sampleCount, 2)
        XCTAssertEqual(second.id, first.id, "Preference ids are stable for idempotent sync")
        let adjusted = try XCTUnwrap(ConversionEngine.factor(from: Fixtures.bench, to: Fixtures.dbBench, rules: rules, personal: second))
        XCTAssertEqual(adjusted.origin, .personal)
        XCTAssertEqual(adjusted.baseValue, 0.75)
        XCTAssertEqual(adjusted.value, 0.70, accuracy: 0.0001) // 0.75 + (0.65 − 0.75) × 0.5
    }
}

final class RecommendationTests: XCTestCase {
    let library = ExerciseLibrary.exercises

    func testPushWithoutHistoryStartsWithChestCompoundAndStaysInFocus() {
        let ranked = RecommendationEngine.rankExercises(for: .push, library: library, usage: [:], now: Fixtures.date(26))
        XCTAssertEqual(ranked.first?.muscleGroup, .chest)
        XCTAssertTrue(ranked.first?.isCompound ?? false)
        XCTAssertTrue(ranked.allSatisfy { [.chest, .shoulders, .triceps].contains($0.muscleGroup) })
        XCTAssertFalse(ranked.contains { $0.movementPattern == .rearDeltFly })
        // Diversity: the first five are not all chest exercises.
        XCTAssertGreaterThan(Set(ranked.prefix(5).map(\.muscleGroup)).count, 1)
    }

    func testPersonalHistoryIsPrioritised() {
        let usage: [UUID: ExerciseUsage] = [
            Fixtures.machinePress.id: ExerciseUsage(sessionCount: 8, lastUsed: Fixtures.date(24)),
        ]
        let ranked = RecommendationEngine.rankExercises(for: .push, library: library, usage: usage, now: Fixtures.date(26))
        XCTAssertEqual(ranked.first?.id, Fixtures.machinePress.id)
    }

    func testRankingIsDeterministic() {
        let a = RecommendationEngine.rankExercises(for: .fullBody, library: library, usage: [:], now: Fixtures.date(26))
        let b = RecommendationEngine.rankExercises(for: .fullBody, library: library, usage: [:], now: Fixtures.date(26))
        XCTAssertEqual(a.map(\.id), b.map(\.id))
        XCTAssertTrue(a.allSatisfy(\.isCompound))
    }

    func testExcludedExercisesAreSkipped() {
        let ranked = RecommendationEngine.rankExercises(
            for: .push, library: library, usage: [:], excluding: [Fixtures.bench.id], now: Fixtures.date(26)
        )
        XCTAssertFalse(ranked.contains { $0.id == Fixtures.bench.id })
    }

    func testSingleMuscleFocus() {
        let ranked = RecommendationEngine.rankExercises(for: .muscle(.biceps), library: library, usage: [:])
        XCTAssertFalse(ranked.isEmpty)
        XCTAssertTrue(ranked.allSatisfy { $0.muscleGroup == .biceps })
    }

    func testAlternativesPreferSameConversionGroup() {
        let alternatives = RecommendationEngine.alternatives(for: Fixtures.machinePress, library: library, usage: [:])
        let names = alternatives.prefix(3).map(\.name)
        XCTAssertTrue(names.contains("Dumbbell Bench Press"))
        XCTAssertTrue(names.contains("Bench Press"))
        XCTAssertFalse(alternatives.contains { $0.id == Fixtures.machinePress.id })
    }
}
