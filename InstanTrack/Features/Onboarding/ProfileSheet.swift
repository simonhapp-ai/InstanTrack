import SwiftUI
import InstanTrackKit

/// Profile & goals (from the camera's top-left): goals, what counts as "goal reached", AI and permissions.
struct ProfileSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var goals = DailyGoals.standard
    @State private var profile = BodyProfile()
    private let ai = AppleFoodAI()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    GoalSummaryCard(goals: goals)
                    CardSection("Tagesziel anpassen") {
                        goalRow("Kalorien", value: $goals.kcal, step: 50, unit: "kcal")
                        goalRow("Eiweiß", value: $goals.protein, step: 5, unit: "g")
                        goalRow("Kohlenhydrate", value: $goals.carbs, step: 5, unit: "g")
                        goalRow("Fett", value: $goals.fat, step: 2, unit: "g")
                        goalRow("Wasser", value: $goals.waterMl, step: 250, unit: "ml", showsDivider: false)
                        Button("Aus meinen Angaben neu berechnen") { goals = GoalCalculator.goals(for: profile) }
                            .buttonStyle(.secondary)
                    }
                    CardSection("Ziel erreicht heißt") {
                        let rule = model.data.goalRule
                        Text("Kalorien zwischen \(Int(rule.minKcalFraction * 100)) und \(Int(rule.maxKcalFraction * 100)) % deines Ziels und mindestens \(Int(rule.minProteinFraction * 100)) % Eiweiß.")
                            .font(.subheadline)
                        Text("Gilt für deine Flammen mit Freunden.").font(.caption).foregroundStyle(.secondary)
                    }
                    CardSection("KI") {
                        CardRow(title: "Apple Intelligence", subtitle: aiText, showsDivider: false) {
                            Image(systemName: ai.availability.isReady ? "checkmark.circle.fill" : "xmark.circle")
                                .foregroundStyle(ai.availability.isReady ? Theme.teal : .secondary)
                        }
                        Text("Erkennung läuft auf deinem iPhone. Ohne KI funktionieren Barcode, Suche und Sprechen trotzdem.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    CardSection("Berechtigungen") {
                        Text("Kamera, Mikrofon, Mitteilungen und Apple Health änderst du in den iOS-Einstellungen.").font(.subheadline)
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            Link("Einstellungen öffnen", destination: url).font(.subheadline.weight(.bold))
                        }
                    }
                }
                .padding(20)
            }
            .background(Theme.background)
            .navigationTitle("Profil & Ziele")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Sichern") {
                        model.update(goals: goals)
                        model.update(profile: profile)
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
            .onAppear {
                goals = model.goals
                profile = model.data.profile ?? BodyProfile()
            }
        }
    }

    private var aiText: String {
        switch ai.availability {
        case .ready: ai.supportsPhotos ? "Fotos und Text" : "Text (Fotos ab iOS 27)"
        case .unavailable(let reason): reason
        }
    }

    private func goalRow(_ title: String, value: Binding<Double>, step: Double, unit: String, showsDivider: Bool = true) -> some View {
        CardRow(title: title, showsDivider: showsDivider) {
            HStack(spacing: 10) {
                Button { value.wrappedValue = max(0, value.wrappedValue - step) } label: { Image(systemName: "minus").frame(width: 36) }
                    .buttonStyle(.secondary).accessibilityLabel("\(title) weniger")
                Text("\(Int(value.wrappedValue)) \(unit)").font(.headline.weight(.heavy)).monospacedDigit().frame(minWidth: 86)
                Button { value.wrappedValue += step } label: { Image(systemName: "plus").frame(width: 36) }
                    .buttonStyle(.secondary).accessibilityLabel("\(title) mehr")
            }
        }
    }
}
