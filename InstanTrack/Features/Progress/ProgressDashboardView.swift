import Charts
import SwiftUI
import InstanTrackKit

/// Three charts, no more: body weight, exercise weight/volume, estimated 1RM.
struct ProgressDashboardView: View {
    enum ExerciseMetric: String, CaseIterable, Identifiable {
        case weight = "Top weight"
        case volume = "Volume"
        case oneRepMax = "Est. 1RM"
        var id: String { rawValue }
    }

    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @State private var selectedExerciseId: UUID?
    @State private var metric: ExerciseMetric = .weight
    @State private var healthWeights: [WeightPoint] = []

    var body: some View {
        let _ = session.store.revision
        let display = session.weightDisplay
        let trained = WorkoutInsights.trainedExercises(history: workout.history, catalog: workout.catalog)

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    bodyWeightSection(display: display)
                    exerciseSection(trained: trained, display: display)
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Progress")
            .task {
                healthWeights = await session.health.bodyMass(days: 90)
                if selectedExerciseId == nil { selectedExerciseId = trained.first?.id }
            }
        }
    }

    // MARK: Body weight

    private func bodyWeightSection(display: WeightDisplay) -> some View {
        let manual = session.profiles.bodyWeights().map { WeightPoint(date: $0.measuredAt, value: $0.weightKg) }
        let points = RollingAverage.dailyValues(manual + healthWeights)
        let averages = RollingAverage.calculateRollingAverage(manual + healthWeights)
        return Card {
            SectionLabel("Body weight")
            if points.count < 2 {
                Text("Log your weight on a few days to see the trend and 7-day average.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Chart {
                    ForEach(points) { point in
                        PointMark(x: .value("Day", point.date, unit: .day),
                                  y: .value("Weight", display.unit.fromKilograms(point.value)))
                            .foregroundStyle(.secondary)
                            .symbolSize(30)
                    }
                    ForEach(averages) { point in
                        LineMark(x: .value("Day", point.date, unit: .day),
                                 y: .value("7-day average", display.unit.fromKilograms(point.value)))
                            .foregroundStyle(Theme.accent)
                            .interpolationMethod(.monotone)
                    }
                }
                .chartYScale(domain: .automatic(includesZero: false))
                .frame(height: 180)
                .accessibilityLabel("Body weight chart")
                .accessibilityValue(averages.last.map { "7-day average \(display.bodyWeight($0.value))" } ?? "")
                HStack(spacing: 12) {
                    Label("Daily", systemImage: "circle.fill").foregroundStyle(.secondary)
                    Label("7-day average", systemImage: "line.diagonal").foregroundStyle(Theme.accent)
                }
                .font(.caption)
                if !healthWeights.isEmpty {
                    Text("Includes Apple Health measurements (on this device only).").font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
    }

    // MARK: Exercise

    private func exerciseSection(trained: [ExerciseDefinition], display: WeightDisplay) -> some View {
        Card {
            SectionLabel("Exercise progress")
            if trained.isEmpty {
                Text("Finish a workout to see your progress here.").font(.subheadline).foregroundStyle(.secondary)
            } else {
                Picker("Exercise", selection: $selectedExerciseId) {
                    ForEach(trained) { Text($0.name).tag(Optional($0.id)) }
                }
                .pickerStyle(.menu)
                Picker("Metric", selection: $metric) {
                    ForEach(ExerciseMetric.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                if let exercise = trained.first(where: { $0.id == selectedExerciseId }) ?? trained.first {
                    let points = series(for: exercise)
                    if points.count < 2 {
                        Text("Train \(exercise.name) once more to see a trend.").font(.subheadline).foregroundStyle(.secondary)
                    } else {
                        Chart(points) { point in
                            LineMark(x: .value("Date", point.date, unit: .day),
                                     y: .value(metric.rawValue, metric == .volume ? point.value : display.unit.fromKilograms(point.value)))
                                .foregroundStyle(Theme.accent)
                            PointMark(x: .value("Date", point.date, unit: .day),
                                      y: .value(metric.rawValue, metric == .volume ? point.value : display.unit.fromKilograms(point.value)))
                                .foregroundStyle(Theme.accent)
                        }
                        .chartYScale(domain: .automatic(includesZero: metric == .volume))
                        .frame(height: 200)
                        .accessibilityLabel("\(exercise.name) \(metric.rawValue) chart")
                    }
                    if metric == .oneRepMax {
                        Text("Estimated with the Epley formula – an estimate, not a tested max.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    if metric == .volume {
                        Text("Volume = weight × reps (kg).").font(.caption).foregroundStyle(.secondary)
                    }
                    NavigationLink("Full history") { ExerciseHistoryView(exercise: exercise) }
                        .font(.subheadline)
                }
            }
        }
    }

    private func series(for exercise: ExerciseDefinition) -> [WeightPoint] {
        HistoryEngine.history(for: exercise.id, in: workout.history)
            .filter { $0.workoutId != workout.session?.id }
            .reversed()
            .compactMap { performance in
                switch metric {
                case .weight:
                    return performance.topSet.map { WeightPoint(date: performance.date, value: $0.weight) }
                case .volume:
                    return WeightPoint(date: performance.date,
                                       value: WorkoutMath.calculateVolume(performance.sets, loadType: exercise.loadType))
                case .oneRepMax:
                    let best = performance.sets.map(\.estimatedOneRepMax).max() ?? 0
                    return best > 0 ? WeightPoint(date: performance.date, value: best) : nil
                }
            }
    }
}
