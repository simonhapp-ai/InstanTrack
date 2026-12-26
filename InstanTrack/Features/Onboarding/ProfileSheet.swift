import PhotosUI
import SwiftUI
import InstanTrackKit

extension Bundle {
    var appVersion: String {
        let version = object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–"
        let build = object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–"
        return "\(version) (\(build))"
    }
}

/// Top right in Tagebuch and Freunde: "Profil" (you, account, AI, legal) and one tap further "Ziele" (everything about the daily goal).
struct ProfileSheet: View {
    enum Page: String, CaseIterable { case profile = "Profil", goals = "Ziele" }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var page: Page = UIPreview.name == "profile-goals" ? .goals : .profile
    @State private var goals = DailyGoals.standard
    @State private var profile = BodyProfile()
    @State private var name = ""
    @State private var pickedPhoto: PhotosPickerItem?
    @State private var showPhotoPicker = false
    @State private var showSignIn = false
    @State private var showAddFriend = false
    @State private var confirmDelete = false
    @State private var confirmSignOut = false
    @State private var asking: OpenPoint?
    @State private var accountMessage: String?

    private var goalsChanged: Bool { goals != model.goals || profile != (model.data.profile ?? BodyProfile(everyday: nil)) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    switch page {
                    case .profile: profilePage
                    case .goals: goalsPage
                    }
                }
                .padding(20)
            }
            .id(page)
            .background(Theme.background)
            .safeAreaInset(edge: .top, spacing: 0) {
                SegmentTiles(options: Page.allCases, title: \.rawValue, selection: $page)
                    .padding(.horizontal, 20).padding(.vertical, 10)
                    .background(Theme.background)
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle(page.rawValue)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if goalsChanged { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(goalsChanged ? "Sichern" : "Fertig", action: save).fontWeight(.bold)
                }
            }
            .onAppear {
                goals = model.goals
                profile = model.data.profile ?? BodyProfile(everyday: nil)
                name = model.account?.displayName ?? ""
            }
            .onChange(of: model.account?.displayName) { _, new in name = new ?? "" }
            // New body data → new base goal; opening the sheet itself changes nothing.
            .onChange(of: profile) { _, new in if new != model.data.profile { goals = GoalCalculator.goals(for: new) } }
            .photosPicker(isPresented: $showPhotoPicker, selection: $pickedPhoto, matching: .images)
            .task(id: pickedPhoto) {
                guard let bytes = try? await pickedPhoto?.loadTransferable(type: Data.self), let image = UIImage(data: bytes) else { return }
                model.setAvatar(image)
                pickedPhoto = nil
            }
            .sheet(isPresented: $showSignIn) { SignInSheet() }
            .sheet(item: $asking) { point in
                if point == .microphone {
                    PermissionsStep { model.markPermissionsAsked(); asking = nil }.background(Theme.background)
                } else {
                    AIConsentPage { asking = nil }
                }
            }
            .sheet(isPresented: $showAddFriend) { AddFriendSheet() }
            // A swipe down would silently drop the new goals.
            .interactiveDismissDisabled(goalsChanged)
            .confirmationDialog("Abmelden?", isPresented: $confirmSignOut, titleVisibility: .visible) {
                Button("Abmelden", role: .destructive) { Task { await model.signOut() } }
            } message: {
                Text("Deine Chats verschwinden von diesem iPhone, auch gespeicherte Nachrichten. Freunde und Flammen sind wieder da, wenn du dich hier wieder anmeldest. Dein Tagebuch bleibt.")
            }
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

    private func save() {
        if goalsChanged { model.update(goals: goals, profile: profile) }
        rename()
        dismiss()
    }

    private func rename() {
        let new = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !new.isEmpty else { return name = model.account?.displayName ?? "" }
        Task { await model.rename(to: new) }
    }

    // MARK: Profil

    @ViewBuilder
    private var profilePage: some View {
        if !model.openPoints.isEmpty { openCard }
        header
        accountSection
        InstanTrainCard()
        CardSection("KI") {
            CardRow(title: "Essen auf Fotos erkennen", subtitle: serverPhotoText) {
                Toggle("Essen auf Fotos erkennen", isOn: Binding(get: { model.usesServerPhotos }, set: { model.setPhotoAIConsent($0) }))
                    .labelsHidden().tint(Theme.teal).disabled(!model.serverPhotosAvailable)
            }
            CardRow(title: "Gesagtes genau auswerten", subtitle: serverTextText, showsDivider: false) {
                Toggle("Gesagtes genau auswerten", isOn: Binding(get: { model.usesServerTexts }, set: { model.setTextAIConsent($0) }))
                    .labelsHidden().tint(Theme.teal).disabled(!model.serverPhotosAvailable)
            }
            Text("Die Nährwerte kommen aus einer Tabelle mit über 7.000 Lebensmitteln, die in der App steckt. Korrigierst du eine Menge, schätzt die App beim nächsten Mal näher an dir – das passiert nur auf deinem iPhone.")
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
        if model.account != nil {
            VStack(spacing: 14) {
                Button { confirmSignOut = true } label: { Text("Abmelden").frame(maxWidth: .infinity) }
                    .buttonStyle(.secondary)
                Button("Konto löschen", role: .destructive) { confirmDelete = true }
                    .font(.subheadline.weight(.bold))
                    .frame(maxWidth: .infinity, minHeight: 44)
                if let accountMessage { Text(accountMessage).font(.footnote.weight(.semibold)).foregroundStyle(.secondary) }
            }
        }
    }

    /// What the app still needs to know, each with the way to answer it.
    private var openCard: some View {
        CardSection("Noch offen") {
            ForEach(model.openPoints) { point in
                Button { answer(point) } label: {
                    HStack(spacing: 12) {
                        OpenMark(size: 26)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(point.title).font(.subheadline.weight(.heavy)).foregroundStyle(.primary)
                            Text(point.reason).font(.caption).foregroundStyle(.secondary)
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.subheadline.weight(.heavy)).foregroundStyle(.tertiary)
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func answer(_ point: OpenPoint) {
        switch point {
        case .ai, .microphone: asking = point
        case .goal: page = .goals
        }
    }

    /// Picture, name and three numbers – as in InstanTrain.
    private var header: some View {
        VStack(spacing: 14) {
            Menu {
                Button("Foto auswählen", systemImage: "photo.on.rectangle") { showPhotoPicker = true }
                if model.myAvatar != nil {
                    Button("Foto entfernen", systemImage: "trash", role: .destructive) { model.removeAvatar() }
                }
            } label: {
                MyAvatar(size: 112)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "camera.fill").font(.caption.weight(.heavy)).foregroundStyle(.white)
                            .frame(width: 34, height: 34)
                            .background(Theme.accent, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.background, lineWidth: 3))
                            .offset(x: 2, y: 2)
                    }
            }
            .accessibilityLabel("Profilbild ändern")
            VStack(spacing: 4) {
                if model.account != nil {
                    TextField("Dein Name", text: $name)
                        .font(.title2.weight(.heavy)).multilineTextAlignment(.center)
                        .textContentType(.givenName).submitLabel(.done)
                        .onSubmit(rename)
                        .accessibilityHint("So sehen dich deine Freunde")
                } else {
                    Text("Dein Profil").font(.title2.weight(.heavy))
                }
                Text(model.account == nil ? "Ohne Konto – alles bleibt auf diesem iPhone" : "Freunde und Gruppen sehen deinen Namen und dein Bild")
                    .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            HStack(spacing: 10) {
                ProfileNumber(value: model.trackScore.formatted(), label: "Track Score", symbol: "camera.fill", color: Theme.accent)
                ProfileNumber(value: "\(model.diaryStreak)", label: model.diaryStreak == 1 ? "Tag Serie" : "Tage Serie", symbol: "flame.fill", color: Theme.flame)
                ProfileNumber(value: "\(model.friends.count { !$0.isDemo })", label: "Freunde", symbol: "person.2.fill", color: Theme.teal)
            }
        }
        .frame(maxWidth: .infinity)
    }

    // MARK: Ziele

    @ViewBuilder
    private var goalsPage: some View {
        GoalSummaryCard(goals: goals)
        BodyProfileFields(profile: $profile)
        CardSection("Grundziel anpassen") {
            goalRow("Kalorien", value: $goals.kcal, step: 50, unit: "kcal", min: 800)
            goalRow("Eiweiß", value: $goals.protein, step: 5, unit: "g")
            goalRow("Kohlenhydrate", value: $goals.carbs, step: 5, unit: "g")
            goalRow("Fett", value: $goals.fat, step: 2, unit: "g")
            goalRow("Wasser", value: $goals.waterMl, step: 250, unit: "ml", min: 250, showsDivider: false)
            Button("Aus meinen Angaben neu berechnen") { goals = GoalCalculator.goals(for: profile) }
                .buttonStyle(.secondary)
        }
        CardSection("Ziel erreicht heißt") {
            let rule = model.data.goalRule
            Text("Kalorien zwischen \(Int(rule.minKcalFraction * 100)) und \(Int(rule.maxKcalFraction * 100)) % deines Tagesziels (mit Schritten und Sport) und mindestens \(Int(rule.minProteinFraction * 100)) % Eiweiß.")
                .font(.subheadline)
            Text("Dann ist der Tag im Tagebuch türkis. Für Flammen zählt das Ziel nicht – nur Frühstück, Mittag und Abend.").font(.caption).foregroundStyle(.secondary)
        }
    }

    private var serverPhotoText: String {
        model.serverPhotosAvailable
            ? "Schätzt auch die Menge. Dein Essensfoto geht dafür an unseren Server und an Cloudflare (auch USA) und wird dort nicht gespeichert."
            : "Schätzt auch die Menge. Dafür brauchst du ein Instan-Konto."
    }

    private var serverTextText: String {
        model.serverPhotosAvailable
            ? "Versteht lange Sätze und schätzt Mengen. Der Text (nicht deine Stimme) geht dafür an unseren Server und an Cloudflare (auch USA) und wird dort nicht gespeichert."
            : "Versteht lange Sätze und schätzt Mengen. Dafür brauchst du ein Instan-Konto."
    }

    @ViewBuilder
    private var accountSection: some View {
        if let account = model.account {
            CardSection("Instan-Konto") {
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
            }
        } else {
            CardSection("Instan-Konto") {
                Text("Für die KI, Freunde und Flammen. Ein Konto für InstanTrack und InstanTrain.").font(.subheadline)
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

    private func goalRow(_ title: String, value: Binding<Double>, step: Double, unit: String, min lowest: Double = 0, showsDivider: Bool = true) -> some View {
        CardRow(title: title, showsDivider: showsDivider) {
            HStack(spacing: 10) {
                Button { value.wrappedValue = max(lowest, value.wrappedValue - step) } label: { Image(systemName: "minus").frame(width: 36) }
                    .buttonStyle(.secondary).accessibilityLabel("\(title) weniger")
                Text("\(Int(value.wrappedValue)) \(unit)").font(.headline.weight(.heavy)).monospacedDigit().frame(minWidth: 86)
                Button { value.wrappedValue += step } label: { Image(systemName: "plus").frame(width: 36) }
                    .buttonStyle(.secondary).accessibilityLabel("\(title) mehr")
            }
        }
    }
}
