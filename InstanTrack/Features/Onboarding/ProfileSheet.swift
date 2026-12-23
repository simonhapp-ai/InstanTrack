import SwiftUI
import InstanTrackKit

extension Bundle {
    var appVersion: String {
        let version = object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
        let build = object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–"
        return "\(version) (\(build))"
    }
}

/// Profile & goals (from the camera's top-left): goals, what counts as "goal reached", AI and permissions.
struct ProfileSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var goals = DailyGoals.standard
    @State private var profile = BodyProfile()
    @State private var name = ""
    @State private var showSignIn = false
    @State private var showAddFriend = false
    @State private var confirmDelete = false
    @State private var accountMessage: String?
    private let ai = AppleFoodAI()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    accountSection
                    GoalSummaryCard(goals: goals)
                    BodyProfileFields(profile: $profile)
                    CardSection("Grundziel anpassen") {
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
                        Text("Kalorien zwischen \(Int(rule.minKcalFraction * 100)) und \(Int(rule.maxKcalFraction * 100)) % deines Tagesziels (mit Schritten und Sport) und mindestens \(Int(rule.minProteinFraction * 100)) % Eiweiß.")
                            .font(.subheadline)
                        Text("Gilt für deine Flammen mit Freunden.").font(.caption).foregroundStyle(.secondary)
                    }
                    CardSection("KI") {
                        CardRow(title: "Genaue Foto-Erkennung", subtitle: serverPhotoText) {
                            Toggle("Genaue Foto-Erkennung", isOn: Binding(get: { model.usesServerPhotos }, set: { model.setPhotoAIConsent($0) }))
                                .labelsHidden().tint(Theme.teal).disabled(!model.serverPhotosAvailable)
                        }
                        CardRow(title: "Foto-Erkennung auf dem iPhone", subtitle: "Immer da, auch ohne Internet – erkennt, was auf dem Teller ist.") {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.teal)
                        }
                        CardRow(title: "Apple Intelligence", subtitle: aiText, showsDivider: false) {
                            Image(systemName: ai.availability.isReady ? "checkmark.circle.fill" : "minus.circle")
                                .foregroundStyle(ai.availability.isReady ? Theme.teal : .secondary)
                        }
                        Text("Korrigierst du eine Menge, schätzt die App beim nächsten Mal näher an dir – das passiert nur auf deinem iPhone. Ohne die genaue Erkennung bleiben deine Fotos beim Erkennen auf dem iPhone. Hat es Apple Intelligence für Fotos, wird immer das genutzt.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    CardSection("Berechtigungen") {
                        Text("Kamera, Mikrofon, Mitteilungen und Apple Health änderst du in den iOS-Einstellungen.").font(.subheadline)
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            Link("Einstellungen öffnen", destination: url).font(.subheadline.weight(.bold))
                        }
                    }
                    CardSection("Rechtliches") {
                        NavigationLink { PrivacyPolicyView() } label: { legalRow("Datenschutz", symbol: "hand.raised.fill") }
                        NavigationLink { ImpressumView() } label: { legalRow("Impressum & Datenquellen", symbol: "info.circle.fill") }
                        Link(destination: URL(string: "mailto:\(Impressum.email)?subject=InstanTrack%20Support")!) {
                            legalRow("Hilfe & Kontakt", symbol: "envelope.fill")
                        }
                        Text("InstanTrack \(Bundle.main.appVersion)").font(.caption).foregroundStyle(.secondary)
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
                        model.update(goals: goals, profile: profile)
                        let newName = name
                        Task { await model.rename(to: newName) }
                        dismiss()
                    }
                    .fontWeight(.bold)
                }
            }
            .onAppear {
                goals = model.goals
                profile = model.data.profile ?? BodyProfile(everyday: nil)
                name = model.account?.displayName ?? ""
            }
            // New body data → new base goal; opening the sheet itself changes nothing.
            .onChange(of: profile) { _, new in if new != model.data.profile { goals = GoalCalculator.goals(for: new) } }
            .sheet(isPresented: $showSignIn) { SignInSheet() }
            .sheet(isPresented: $showAddFriend) { AddFriendSheet() }
            .confirmationDialog("Instan-Konto löschen?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Konto endgültig löschen", role: .destructive) {
                    Task {
                        do { try await model.deleteAccount() } catch { accountMessage = error.localizedDescription }
                    }
                }
            } message: {
                Text("Das löscht dein Konto für InstanTrack und InstanTrain – auch deine InstanTrain-Daten in der Cloud. Das kann man nicht rückgängig machen. Dein Tagebuch auf diesem iPhone bleibt.")
            }
        }
    }

    private var serverPhotoText: String {
        model.serverPhotosAvailable
            ? "Schätzt auch die Menge. Dein Essensfoto geht dafür an unseren Server und an Cloudflare (auch USA) und wird dort nicht gespeichert."
            : "Schätzt auch die Menge. Dafür brauchst du ein Instan-Konto."
    }

    @ViewBuilder
    private var accountSection: some View {
        if let account = model.account {
            CardSection("Instan-Konto") {
                CardRow(title: "Name", subtitle: "So sehen dich deine Freunde.") {
                    TextField("Name", text: $name)
                        .multilineTextAlignment(.trailing)
                        .font(.body.weight(.bold))
                        .textContentType(.givenName)
                        .frame(maxWidth: 170)
                }
                if let code = account.friendCode {
                    CardRow(title: "Dein Freundescode") {
                        Button { showAddFriend = true } label: {
                            Text(AddFriendSheet.spaced(code)).font(.body.weight(.heavy)).monospaced().foregroundStyle(Theme.accent)
                        }
                        .accessibilityHint("Code teilen oder Freund hinzufügen")
                    }
                }
                CardRow(title: "Angemeldet", subtitle: account.email ?? "Mit Apple", showsDivider: false) { EmptyView() }
                Text("Dasselbe Konto wie in InstanTrain. Dein Tagebuch bleibt auf diesem iPhone und in deinem iCloud-Backup.")
                    .font(.caption).foregroundStyle(.secondary)
                if let accountMessage { Text(accountMessage).font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
                Button { Task { await model.signOut() } } label: { Text("Abmelden").frame(maxWidth: .infinity) }
                    .buttonStyle(.secondary)
                Button("Konto löschen", role: .destructive) { confirmDelete = true }
                    .font(.subheadline.weight(.bold))
                    .frame(maxWidth: .infinity)
            }
        } else {
            CardSection("Instan-Konto") {
                Text("Für Freunde, Chats und Flammen. Ein Konto für InstanTrack und InstanTrain.").font(.subheadline)
                Button("Anmelden oder Konto erstellen") { showSignIn = true }.buttonStyle(.primary)
            }
        }
    }

    private func legalRow(_ title: String, symbol: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol).foregroundStyle(Theme.accent).frame(width: 24)
            Text(title).font(.body.weight(.semibold)).foregroundStyle(.primary)
            Spacer()
            Image(systemName: "chevron.right").font(.caption.weight(.heavy)).foregroundStyle(.secondary)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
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
