import SwiftUI
import InstanTrackKit

/// Profile (top-right on Home): program, personal data, strength, bio age, settings.
struct ProfileView: View {
    @Environment(AppModel.self) private var model
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirmingDelete = false
    @State private var deleteError: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    NavigationLink { GoalEditView() } label: { programCard }
                }

                Section {
                    NavigationLink { PersonalDataView() } label: {
                        Label("Persönliche Daten", systemImage: "person.text.rectangle")
                    }
                    NavigationLink { StrengthOriginView() } label: {
                        Label("Woher kommen deine Werte?", systemImage: "questionmark.circle")
                    }
                    NavigationLink { StrengthProfileView() } label: {
                        Label {
                            HStack {
                                Text("Kraft & Ausdauer")
                                Spacer()
                                Text(workout.strengthProfile.level.displayName).foregroundStyle(.secondary)
                            }
                        } icon: { Image(systemName: "bolt.heart") }
                    }
                    NavigationLink { BioAgeView() } label: {
                        Label("Bio-Age-Rechner", systemImage: "hourglass")
                    }
                    Button {
                        dismiss()
                        model.isOnboardingReplayPresented = true
                    } label: {
                        Label("Fragen neu beantworten", systemImage: "arrow.counterclockwise")
                    }
                }

                Section {
                    NavigationLink { SettingsListView() } label: { Label("Einstellungen", systemImage: "gearshape") }
                    NavigationLink { PrivacyInfoView() } label: { Label("Datenschutz", systemImage: "hand.raised") }
                }

                Section {
                    Button("Abmelden") { Task { await model.signOut() } }
                    Button("Konto löschen", role: .destructive) { isConfirmingDelete = true }
                    if let deleteError { Text(deleteError).font(.footnote).foregroundStyle(.secondary) }
                } footer: {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(session.user.isLocalOnly ? "Lokales Profil – Daten bleiben auf diesem Gerät." : (session.user.email ?? ""))
                        Text("\(model.configuration.appName) \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                    }
                }
            }
            .navigationTitle(session.profile.displayName ?? "Profil")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .confirmationDialog("Konto löschen?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Konto und alle Daten löschen", role: .destructive) {
                    Task {
                        do { try await model.deleteAccount() } catch { deleteError = error.localizedDescription }
                    }
                }
            } message: {
                Text("Alle Trainings, Pläne, Ernährungs- und Gewichtsdaten werden dauerhaft gelöscht – auf diesem Gerät und in der Cloud. Das lässt sich nicht rückgängig machen.")
            }
        }
    }

    private var programCard: some View {
        let profile = session.profile
        return VStack(alignment: .leading, spacing: 6) {
            SectionLabel("Aktuelles Programm")
            Text("Ziel: \(profile.goalPhase.displayName)").font(.title3.weight(.semibold))
            Text([profile.goalPhaseStartedAt.map { "Seit \(DateText.day($0))" },
                  profile.goalEndDate.map { "bis \(DateText.day($0))" }].compactMap { $0 }.joined(separator: " · "))
                .font(.subheadline).foregroundStyle(.secondary)
            if let plan = session.plans.currentPlan() {
                Text("\(plan.name) · \(plan.days.count)× pro Woche").font(.subheadline)
            }
        }
        .padding(.vertical, 4)
    }
}

/// Goal phase, program end and nutrition targets.
struct GoalEditView: View {
    @Environment(SessionServices.self) private var session

    var body: some View {
        Form {
            Section {
                Picker("Ziel", selection: Binding(
                    get: { session.profile.goalPhase },
                    set: { phase in session.updateProfile { $0.goalPhase = phase; $0.goalPhaseStartedAt = .now } }
                )) {
                    ForEach(GoalPhase.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
                .pickerStyle(.segmented)
                Text(session.profile.goalPhase.detail).font(.footnote).foregroundStyle(.secondary)
                DatePicker("Bis", selection: Binding(
                    get: { session.profile.goalEndDate ?? Calendar.current.date(byAdding: .weekOfYear, value: 12, to: .now)! },
                    set: { date in session.updateProfile { $0.goalEndDate = date } }
                ), in: Date.now..., displayedComponents: .date)
                .environment(\.locale, DateText.locale)
            } header: {
                Text("Programm")
            }
            Section {
                HStack {
                    Text("Jetzt")
                    Spacer()
                    Text(session.latestBodyWeight.map(session.weightDisplay.bodyWeight) ?? "–").foregroundStyle(.secondary)
                }
                DecimalWeightField(label: "Wunschgewicht", kilograms: session.profile.targetWeightKg,
                                   unit: session.profile.units) { kg in
                    session.updateProfile { $0.targetWeightKg = kg }
                }
            } header: {
                Text("Körpergewicht")
            } footer: {
                Text("Aus deinem Wunschgewicht berechnet die App Kalorien und Makros – ein Kalorienziel musst du nicht kennen.")
            }
            Section {
                let goal = session.energyGoal()
                Toggle("Automatisch berechnen", isOn: Binding(
                    get: { session.profile.calorieTarget == nil },
                    set: { automatic in
                        session.updateProfile { profile in
                            profile.calorieTarget = automatic ? nil : goal.calories
                            profile.proteinTarget = automatic ? nil : goal.protein
                        }
                    }
                ))
                .tint(Theme.accent)
                if session.profile.calorieTarget == nil {
                    LabeledContent("Heute", value: "\(goal.calories.formatted()) kcal")
                    LabeledContent("Eiweiß · Kohlenhydrate · Fett", value: "\(goal.protein) · \(goal.carbs) · \(goal.fat) g")
                } else {
                    IntegerField(label: "Kalorien", unit: "kcal", value: session.profile.calorieTarget, range: 1000...6000) { value in
                        session.updateProfile { $0.calorieTarget = value }
                    }
                    IntegerField(label: "Eiweiß", unit: "g", value: session.profile.proteinTarget, range: 30...400) { value in
                        session.updateProfile { $0.proteinTarget = value }
                    }
                }
            } header: {
                Text("Ernährungsziele")
            } footer: {
                Text(session.profile.calorieTarget == nil
                     ? "Passt sich täglich an deine Schritte und dein Training an."
                     : "Feste Zahlen ändern sich nicht mit deiner Bewegung.")
            }
        }
        .navigationTitle("Programm anpassen")
    }
}

/// Body weight with decimals ("75,5"), kept in kilograms. Typing isn't reformatted mid-way.
struct DecimalWeightField: View {
    let label: String
    let kilograms: Double?
    let unit: WeightUnit
    let onChange: (Double?) -> Void
    @State private var text = ""
    @State private var didLoad = false

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            TextField("–", text: $text)
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .frame(maxWidth: 100)
                .accessibilityLabel(label)
                .onChange(of: text) { _, value in
                    let kg = Double(value.replacingOccurrences(of: ",", with: ".")).map(unit.toKilograms)
                    if value.isEmpty { onChange(nil) } else if let kg, (30...300).contains(kg) { onChange(kg) }
                }
            Text(unit.symbol).foregroundStyle(.secondary)
        }
        .onAppear {
            guard !didLoad else { return }
            didLoad = true
            text = kilograms.map { unit.fromKilograms($0).formatted(.number.precision(.fractionLength(0...1)).locale(DateText.locale)) } ?? ""
        }
    }
}

struct PersonalDataView: View {
    @Environment(SessionServices.self) private var session
    @State private var isLoggingWeight = false

    var body: some View {
        Form {
            Section {
                TextField("Name", text: Binding(
                    get: { session.profile.displayName ?? "" },
                    set: { value in session.updateProfile { $0.displayName = value.isEmpty ? nil : value } }
                ))
                Picker("Geschlecht", selection: Binding(
                    get: { session.profile.sex },
                    set: { value in session.updateProfile { $0.sex = value } }
                )) {
                    Text("Keine Angabe").tag(Sex?.none)
                    ForEach(Sex.allCases, id: \.self) { Text($0.displayName).tag(Sex?.some($0)) }
                }
                IntegerField(label: "Geburtsjahr", unit: "", value: session.profile.birthYear, range: 1920...2015) { value in
                    session.updateProfile { $0.birthYear = value }
                }
                IntegerField(label: "Größe", unit: "cm", value: session.profile.heightCm.map { Int($0) }, range: 120...230) { value in
                    session.updateProfile { $0.heightCm = value.map(Double.init) }
                }
                Picker("Erfahrung", selection: Binding(
                    get: { session.profile.experience ?? .underOneYear },
                    set: { value in session.updateProfile { $0.experience = value } }
                )) {
                    ForEach(ExperienceLevel.allCases, id: \.self) { Text($0.displayName).tag($0) }
                }
            } footer: {
                Text("Geschlecht, Gewicht und Erfahrung helfen, Startgewichte realistisch zu schätzen.")
            }
            Section("Körpergewicht") {
                if let weight = session.latestBodyWeight {
                    LabeledContent("Aktuell", value: session.weightDisplay.bodyWeight(weight))
                }
                Button("Gewicht eintragen") { isLoggingWeight = true }
            }
            Section("Einschränkungen") {
                FlowLayout {
                    ForEach(Injury.allCases) { injury in
                        let selected = session.profile.injuries?.contains(injury) ?? false
                        ChoiceChip(title: injury.displayName, isSelected: selected) {
                            session.updateProfile { profile in
                                var list = profile.injuries ?? []
                                if selected { list.removeAll { $0 == injury } } else { list.append(injury) }
                                profile.injuries = list
                            }
                        }
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .navigationTitle("Persönliche Daten")
        .sheet(isPresented: $isLoggingWeight) { LogBodyWeightView().presentationDetents([.height(280)]) }
    }
}

struct IntegerField: View {
    let label: String
    let unit: String
    let value: Int?
    var range: ClosedRange<Int> = 1...20_000
    let onChange: (Int?) -> Void

    var body: some View {
        HStack {
            Text(label)
            Spacer()
            TextField("–", text: Binding(
                get: { value.map { String($0) } ?? "" },
                set: { text in
                    let number = Int(text.filter(\.isNumber))
                    onChange(number.flatMap { range.contains($0) ? $0 : nil })
                }
            ))
            .keyboardType(.numberPad)
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 100)
            if !unit.isEmpty { Text(unit).foregroundStyle(.secondary) }
        }
    }
}

struct SettingsListView: View {
    @Environment(SessionServices.self) private var session
    @AppStorage("reminder.enabled") private var reminderEnabled = false
    @AppStorage("reminder.hour") private var reminderHour = 18
    @State private var healthMessage: String?
    @State private var reminderMessage: String?

    var body: some View {
        Form {
            Section("Einheiten") {
                Picker("Gewicht", selection: Binding(
                    get: { session.profile.units },
                    set: { unit in session.updateProfile { $0.units = unit } }
                )) {
                    ForEach(WeightUnit.allCases, id: \.self) { Text($0.symbol).tag($0) }
                }
                .pickerStyle(.segmented)
            }

            Section {
                if session.health.isAvailable {
                    Button(session.health.hasRequestedAuthorization ? "Apple Health verbunden" : "Apple Health verbinden") {
                        Task {
                            do {
                                try await session.health.requestAuthorization()
                                session.analytics.track(.healthkitConnected)
                                healthMessage = "Schritte und Schlaf erscheinen jetzt auf Home."
                            } catch {
                                healthMessage = "Apple Health konnte nicht verbunden werden."
                            }
                        }
                    }
                } else {
                    Text("Apple Health ist auf diesem Gerät nicht verfügbar.").foregroundStyle(.secondary)
                }
                if let healthMessage { Text(healthMessage).font(.footnote).foregroundStyle(.secondary) }
            } header: {
                Text("Apple Health")
            } footer: {
                Text("Gelesen werden nur Schritte und Schlaf. Die Daten bleiben auf deinem Gerät und werden nie für Werbung oder Analysen genutzt. Den Zugriff änderst du jederzeit in der Health-App.")
            }

            Section("Erinnerung") {
                Toggle("Trainingserinnerung", isOn: Binding(
                    get: { reminderEnabled },
                    set: { enabled in Task { await setReminder(enabled) } }
                ))
                if reminderEnabled {
                    Stepper("Täglich um \(reminderHour):00 Uhr", value: $reminderHour, in: 5...22)
                        .onChange(of: reminderHour) { _, _ in Task { await setReminder(true) } }
                }
                if let reminderMessage { Text(reminderMessage).font(.footnote).foregroundStyle(.secondary) }
            }

            Section("Synchronisierung") {
                SyncStatusLabel(status: session.sync.status)
                if !session.user.isLocalOnly {
                    Button("Jetzt synchronisieren") { Task { await session.sync.syncNow() } }
                }
            }
        }
        .navigationTitle("Einstellungen")
    }

    private func setReminder(_ enabled: Bool) async {
        if enabled {
            let ok = await session.reminders.enableDailyReminder(hour: reminderHour, minute: 0)
            reminderEnabled = ok
            reminderMessage = ok ? nil : "Mitteilungen sind für diese App in den Einstellungen ausgeschaltet."
        } else {
            session.reminders.disableReminder()
            reminderEnabled = false
        }
    }
}

struct PrivacyInfoView: View {
    var body: some View {
        List {
            Section("Was gespeichert wird") {
                Text("Deine Trainings, Sätze, Pläne, Ernährung, dein Körpergewicht und Profil – damit die App auf jedem Gerät weiß, was du zuletzt gemacht hast.")
            }
            Section("Wo") {
                Text("Zuerst auf diesem Gerät. Mit Konto zusätzlich in deiner privaten Supabase-Datenbank, geschützt durch Row Level Security: Nur du kannst deine Daten lesen.")
            }
            Section("Apple Health") {
                Text("Schritte und Schlaf werden nur auf diesem Gerät gelesen. Sie werden nicht hochgeladen und nie für Werbung oder Analysen genutzt.")
            }
            Section("Bio-Age") {
                Text("Deine Antworten im Bio-Age-Rechner bleiben auf diesem Gerät.")
            }
            Section("KI") {
                Text("Wenn du KI-Funktionen nutzt, wird nur dein eingegebener Text über unseren Server an Google Gemini geschickt. Die KI entscheidet nie über deine Trainingsdaten oder Nährwerte.")
            }
            Section("Kein Tracking") {
                Text("Keine Werbung und keine Analyse-Dienste von Drittanbietern.")
            }
        }
        .navigationTitle("Datenschutz")
    }
}
