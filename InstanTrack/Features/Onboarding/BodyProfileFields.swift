import SwiftUI
import InstanTrackKit

/// The questions behind the fixed base goal – the same in the onboarding, in the profile and for people
/// who had the app before the flexible goal.
struct BodyProfileFields: View {
    @Binding var profile: BodyProfile

    var body: some View {
        CardSection("Ziel") {
            SegmentTiles(options: WeightGoal.allCases, title: \.title, selection: $profile.goal)
        }
        CardSection("Du") {
            SegmentTiles(options: BiologicalSex.allCases, title: \.title, selection: $profile.sex)
            stepperRow("Alter", value: Binding(get: { Double(profile.age) }, set: { profile.age = Int($0) }), range: 14...99, step: 1, unit: "Jahre")
            stepperRow("Größe", value: $profile.heightCm, range: 120...220, step: 1, unit: "cm")
            stepperRow("Gewicht", value: $profile.weightKg, range: 35...250, step: 0.5, unit: "kg", showsDivider: false)
        }
        CardSection("Dein Alltag") {
            Text("Wie viel bewegst du dich bei der Arbeit und zu Hause? Schritte und Sport zählst du hier nicht mit – die kommen jeden Tag extra dazu.")
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            ForEach(EverydayActivity.allCases, id: \.self) { level in
                Button { profile.everyday = level } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(level.title).font(.headline)
                        Text(level.detail).font(.caption).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                }
                .buttonStyle(.tile(selected: profile.everyday == level))
                .accessibilityAddTraits(profile.everyday == level ? .isSelected : [])
            }
        }
    }

    private func stepperRow(_ title: String, value: Binding<Double>, range: ClosedRange<Double>, step: Double, unit: String,
                            showsDivider: Bool = true) -> some View {
        CardRow(title: title, showsDivider: showsDivider) {
            HStack(spacing: 10) {
                Button { value.wrappedValue = max(range.lowerBound, value.wrappedValue - step) } label: {
                    Image(systemName: "minus").frame(width: 40)
                }
                .buttonStyle(.secondary)
                .accessibilityLabel("\(title) weniger")
                Text(step < 1 ? "\(value.wrappedValue.formatted(.number.precision(.fractionLength(1)))) \(unit)" : "\(Int(value.wrappedValue)) \(unit)")
                    .font(.headline.weight(.heavy)).monospacedDigit().frame(minWidth: 78)
                Button { value.wrappedValue = min(range.upperBound, value.wrappedValue + step) } label: {
                    Image(systemName: "plus").frame(width: 40)
                }
                .buttonStyle(.secondary)
                .accessibilityLabel("\(title) mehr")
            }
        }
    }
}

/// One-time question for everyone from before the flexible goal (opened from the card in the Tagebuch).
struct FlexibleGoalSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var profile = BodyProfile()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    BodyProfileFields(profile: $profile)
                    if profile.everyday != nil { GoalSummaryCard(goals: GoalCalculator.goals(for: profile)) }
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle("Flexibles Ziel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        model.update(goals: GoalCalculator.goals(for: profile), profile: profile)
                        dismiss()
                    }
                    .fontWeight(.bold)
                    .disabled(profile.everyday == nil)
                }
            }
            .onAppear { profile = model.data.profile ?? BodyProfile(everyday: nil) }
        }
    }
}

struct FlexibleGoalCard: View {
    @State private var showSheet = UIPreview.name == "everyday"

    var body: some View {
        Card {
            HStack(spacing: 14) {
                IconTile(symbol: "figure.walk", tint: Theme.activity, size: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Neu: Bewegung zählt mit").font(.headline)
                    Text("Schritte und Sport erhöhen ab jetzt dein Tagesziel. Dafür brauchen wir eine Angabe zu deinem Alltag.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Button("Einrichten") { showSheet = true }.buttonStyle(.primary)
        }
        .sheet(isPresented: $showSheet) { FlexibleGoalSheet() }
    }
}
