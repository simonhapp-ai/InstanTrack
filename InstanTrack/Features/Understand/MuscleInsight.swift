import SwiftUI
import InstanTrackKit

/// What the in-map bubble shows for a muscle: strength as % of the biological limit,
/// the three main exercises with estimated start weights, and (in "Verstehen") the week.
struct MuscleInsight: Equatable {
    struct Line: Hashable {
        var title: String
        var value: String
        var source: String
    }

    var muscle: MuscleGroup
    var percent: Int
    var level: StrengthLevel
    var lines: [Line]
    var limitText: String?
    var weekText: String?

    /// - Parameter start: start text + source for an exercise (own history first); nil = profile estimate.
    static func make(_ muscle: MuscleGroup, profile: StrengthProfile, unit: WeightUnit,
                     library: [ExerciseDefinition] = ExerciseLibrary.exercises, usage: [UUID: ExerciseUsage] = [:],
                     start: ((ExerciseDefinition) -> (String, StrengthSource)?)? = nil,
                     weekText: String? = nil) -> MuscleInsight {
        let display = WeightDisplay(unit: unit)
        let lines = StrengthMap.mainExercises(for: muscle, library: library, usage: usage).map { exercise -> Line in
            if let (text, source) = start?(exercise) { return Line(title: exercise.title, value: text, source: source.displayName) }
            let source = (profile.strength(for: exercise)?.source ?? .estimated).displayName
            if let weight = profile.workingWeight(for: exercise, reps: exercise.targetReps) {
                return Line(title: exercise.title, value: "≈ \(display.load(weight, exercise: exercise)) × \(exercise.targetReps)", source: source)
            }
            if let reps = profile.targetReps(for: exercise) {
                return Line(title: exercise.title, value: exercise.unitType == .duration ? "≈ \(reps) s" : "≈ \(reps) Wdh.", source: source)
            }
            return Line(title: exercise.title, value: "\(exercise.repRange.lowerBound)–\(exercise.repRange.upperBound) Wdh.", source: "geschätzt")
        }
        let limit = StrengthMap.limitOneRepMax(for: muscle, profile: profile).map {
            "100 % = biologische Grenze deiner Gewichtsklasse (≈ \(display.withUnit($0.kg)) \($0.exercise.title), 1RM)"
        }
        return MuscleInsight(muscle: muscle, percent: StrengthMap.percent(for: muscle, profile: profile),
                             level: StrengthMap.level(for: muscle, profile: profile), lines: lines, limitText: limit, weekText: weekText)
    }
}

/// The bubble inside the body map.
struct MuscleInsightBubble: View {
    let insight: MuscleInsight
    var onEdit: (() -> Void)?
    let onClose: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 6) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(insight.muscle.displayName).font(.headline.weight(.heavy))
                    if let weekText = insight.weekText {
                        Text(weekText).font(.caption2.weight(.semibold)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 0)
                if let onEdit {
                    Button(action: onEdit) {
                        Image(systemName: "pencil").font(.caption.weight(.heavy)).foregroundStyle(Theme.accent).frame(width: 30, height: 30)
                    }
                    .buttonStyle(.tile(corner: 10))
                    .accessibilityLabel("Genauere Daten für \(insight.muscle.displayName) eingeben")
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text("\(insight.percent) %").font(.title2.weight(.heavy)).monospacedDigit().foregroundStyle(Theme.accent)
                    .contentTransition(.numericText())
                Text(StrengthTier(level: insight.level).label).font(.caption.weight(.heavy)).foregroundStyle(.secondary)
            }
            LimitBar(percent: Double(insight.percent))
            Text("Hauptübungen").font(.caption2.weight(.heavy)).foregroundStyle(.secondary).textCase(.uppercase)
            ForEach(insight.lines, id: \.self) { line in
                VStack(alignment: .leading, spacing: 0) {
                    Text(line.title).font(.caption.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.75)
                    Text(line.value).font(.caption.weight(.heavy)).monospacedDigit().foregroundStyle(Theme.accent)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .contentTransition(.numericText())
                    Text(line.source).font(.system(size: 10, weight: .medium)).foregroundStyle(.tertiary).lineLimit(1)
                }
                .accessibilityElement(children: .combine)
            }
            if let limitText = insight.limitText {
                Text(limitText).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .cardSurface(corner: 16, highlighted: true)
        .shadow(color: .black.opacity(0.08), radius: 10, y: 4)
        // Edited or newly trained values count up in place.
        .animation(reduceMotion ? nil : Theme.Motion.standard, value: insight)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Schließen", onClose)
    }
}

/// 0–100 % of the biological limit with a tick at 70 % ("gut trainiert").
struct LimitBar: View {
    let percent: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ChunkyProgressBar(value: percent / 100, height: 10)
                .overlay(alignment: .leading) {
                    GeometryReader { proxy in
                        Rectangle().fill(Theme.ink.opacity(0.55)).frame(width: 2, height: 14)
                            .offset(x: proxy.size.width * 0.7 - 1, y: -2)
                    }
                }
            GeometryReader { proxy in
                Text("gut trainiert").font(.system(size: 9, weight: .bold)).foregroundStyle(.secondary)
                    .fixedSize()
                    .offset(x: proxy.size.width * 0.7 - 26)
            }
            .frame(height: 11)
        }
        .accessibilityElement()
        .accessibilityLabel("\(Int(percent)) Prozent der biologischen Grenze, 70 Prozent entspricht gut trainiert")
    }
}

/// "Genauere Daten": the reference lifts of a muscle and the body weight (= weight class),
/// with a live preview of the muscle's share of the limit.
struct MuscleStrengthEditor: View {
    let muscle: MuscleGroup
    let unit: WeightUnit
    let profileFor: ([StrengthBenchmark], Double?) -> StrengthProfile
    let onSave: ([StrengthBenchmark], Double?) -> Void
    @State private var benchmarks: [StrengthBenchmark]
    @State private var bodyWeight: Double?
    @Environment(\.dismiss) private var dismiss

    init(muscle: MuscleGroup, unit: WeightUnit, benchmarks: [StrengthBenchmark], bodyWeight: Double?,
         profileFor: @escaping ([StrengthBenchmark], Double?) -> StrengthProfile,
         onSave: @escaping ([StrengthBenchmark], Double?) -> Void) {
        self.muscle = muscle
        self.unit = unit
        self.profileFor = profileFor
        self.onSave = onSave
        _benchmarks = State(initialValue: benchmarks)
        _bodyWeight = State(initialValue: bodyWeight)
    }

    var body: some View {
        let profile = profileFor(benchmarks, bodyWeight)
        let percent = StrengthMap.percent(for: muscle, profile: profile)
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    StepHeader(eyebrow: "Genauere Daten", title: muscle.displayName,
                               message: "Ein Satz, den du sauber schaffst, reicht. Die App rechnet ihn auf alle Übungen für diesen Muskel um.")
                    Card {
                        HStack(alignment: .firstTextBaseline) {
                            Text("\(percent) %").font(.largeTitle.weight(.heavy)).monospacedDigit().foregroundStyle(Theme.accent)
                                .contentTransition(.numericText())
                            Text(StrengthTier(level: StrengthMap.level(for: muscle, profile: profile)).label).font(.headline).foregroundStyle(.secondary)
                        }
                        LimitBar(percent: Double(percent))
                        Text("100 % ist die biologische Grenze deiner Gewichtsklasse – praktisch unerreichbar. Gut trainiert liegt bei etwa 70 %.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    .animation(Theme.Motion.standard, value: percent)
                    ForEach(StrengthMap.anchorExercises(for: muscle)) { exercise in
                        AnchorRow(exercise: exercise, unit: unit, benchmark: Binding(
                            get: { benchmarks.first { $0.exerciseId == exercise.id } },
                            set: { value in
                                benchmarks.removeAll { $0.exerciseId == exercise.id }
                                if let value { benchmarks.append(value) }
                            }
                        ))
                    }
                    Card {
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Körpergewicht").font(.headline)
                                Text("Bestimmt deine Gewichtsklasse.").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button { bodyWeight = max(35, (bodyWeight ?? 75) - 1) } label: {
                                Image(systemName: "minus").font(.headline.weight(.heavy)).foregroundStyle(Theme.accent).frame(width: 38, height: 38)
                            }
                            .buttonStyle(.tile(corner: 12)).accessibilityLabel("Körpergewicht verringern")
                            Text(bodyWeight.map { "\(SetFormatter.weight($0, unit: unit)) \(unit.symbol)" } ?? "–")
                                .font(.headline.weight(.heavy)).monospacedDigit().frame(minWidth: 64)
                            Button { bodyWeight = min(200, (bodyWeight ?? 75) + 1) } label: {
                                Image(systemName: "plus").font(.headline.weight(.heavy)).foregroundStyle(Theme.accent).frame(width: 38, height: 38)
                            }
                            .buttonStyle(.tile(corner: 12)).accessibilityLabel("Körpergewicht erhöhen")
                        }
                    }
                    Button("Übernehmen") {
                        onSave(benchmarks, bodyWeight)
                        dismiss()
                    }
                    .buttonStyle(.primary)
                }
                .padding()
            }
            .background(Theme.background)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
        }
    }
}

/// The editor wired to the signed-in profile (Verstehen, profile): saves benchmarks + body weight.
struct SessionMuscleEditor: View {
    let muscle: MuscleGroup
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let profile = session.profile
        MuscleStrengthEditor(
            muscle: muscle, unit: profile.units, benchmarks: profile.strengthBenchmarks ?? [], bodyWeight: session.latestBodyWeight,
            profileFor: { benchmarks, weight in
                StrengthProfileBuilder.build(library: workout.catalog.all, performances: workout.history, benchmarks: benchmarks,
                                             endurance: profile.endurance, bodyWeight: weight, sex: profile.sex,
                                             experience: profile.experience, age: profile.age())
            },
            onSave: { benchmarks, weight in
                session.updateProfile { $0.strengthBenchmarks = benchmarks }
                if let weight, abs(weight - (session.latestBodyWeight ?? 0)) > 0.05 { session.logBodyWeight(weight) }
            }
        )
    }
}

extension MuscleInsight {
    /// Signed-in variant: own history first (via `WorkoutService.suggestedStart`), plus the week.
    @MainActor
    static func make(_ muscle: MuscleGroup, workout: WorkoutService, session: SessionServices, stats: WeekStats?) -> MuscleInsight {
        let display = session.weightDisplay
        let week = stats.map { "\($0.sets(for: muscle)) Sätze diese Woche · \(RecoveryStatus(lastTrained: $0.lastTrained[muscle]).label)" }
        return make(muscle, profile: workout.strengthProfile, unit: session.profile.units, library: workout.catalog.all,
                    usage: workout.usage, start: { exercise in
                        let suggestion = workout.suggestedStart(for: exercise)
                        guard suggestion.weight != nil || suggestion.reps != nil else { return nil }
                        let source: StrengthSource = switch suggestion.basis {
                        case .ownHistory: .history
                        case .strengthProfile(_, let source): source
                        case .conversion, .none: .estimated
                        }
                        return (StartText.text(suggestion, exercise: exercise, display: display), source)
                    }, weekText: week)
    }
}
