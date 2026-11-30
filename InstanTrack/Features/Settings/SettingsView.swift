import SwiftUI
import InstanTrackKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(SessionServices.self) private var session
    @AppStorage("reminder.enabled") private var reminderEnabled = false
    @AppStorage("reminder.hour") private var reminderHour = 18
    @State private var healthMessage: String?
    @State private var isConfirmingDelete = false
    @State private var deleteError: String?
    @State private var reminderMessage: String?
    @State private var isReplayingIntro = false

    var body: some View {
        @Bindable var session = session
        NavigationStack {
            Form {
                Section("Account") {
                    if session.user.isDemo {
                        Label("Demo mode – data stays on this device", systemImage: "iphone")
                    } else {
                        LabeledContent("E-mail", value: session.user.email ?? "–")
                    }
                    TextField("Name", text: Binding(
                        get: { session.profile.displayName ?? "" },
                        set: { value in session.updateProfile { $0.displayName = value.isEmpty ? nil : value } }
                    ))
                    SyncStatusLabel(status: session.sync.status)
                    if !session.user.isDemo {
                        Button("Sync now") { Task { await session.sync.syncNow() } }
                    }
                }

                Section("Units") {
                    Picker("Weight unit", selection: Binding(
                        get: { session.profile.units },
                        set: { unit in session.updateProfile { $0.units = unit } }
                    )) {
                        ForEach(WeightUnit.allCases, id: \.self) { Text($0.symbol).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }

                Section {
                    Picker("Phase", selection: Binding(
                        get: { session.profile.goalPhase },
                        set: { phase in session.updateProfile { $0.goalPhase = phase; $0.goalPhaseStartedAt = .now } }
                    )) {
                        ForEach(GoalPhase.allCases, id: \.self) { Text($0.displayName).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    numberRow("Calorie target", unit: "kcal", value: session.profile.calorieTarget) { value in
                        session.updateProfile { $0.calorieTarget = value }
                    }
                    numberRow("Protein target", unit: "g", value: session.profile.proteinTarget) { value in
                        session.updateProfile { $0.proteinTarget = value }
                    }
                } header: {
                    Text("Goal")
                } footer: {
                    if let started = session.profile.goalPhaseStartedAt {
                        Text("\(session.profile.goalPhase.displayName) since \(DateText.day(started)).")
                    }
                }

                Section {
                    if session.health.isAvailable {
                        Button(session.health.hasRequestedAuthorization ? "Apple Health connected" : "Connect Apple Health") {
                            Task {
                                do {
                                    try await session.health.requestAuthorization()
                                    session.analytics.track(.healthkitConnected)
                                    healthMessage = "Steps, active energy and body weight will appear where useful."
                                } catch {
                                    healthMessage = "Apple Health couldn't be connected."
                                }
                            }
                        }
                    } else {
                        Text("Apple Health isn't available on this device.").foregroundStyle(.secondary)
                    }
                    if let healthMessage { Text(healthMessage).font(.footnote).foregroundStyle(.secondary) }
                } header: {
                    Text("Apple Health")
                } footer: {
                    Text("Read-only: steps, active energy, body weight. Health data stays on this device and is never used for advertising or analytics. You can change access any time in the Health app.")
                }

                Section {
                    Toggle("Workout reminder", isOn: Binding(
                        get: { reminderEnabled },
                        set: { enabled in Task { await setReminder(enabled) } }
                    ))
                    if reminderEnabled {
                        Stepper("Daily at \(reminderHour):00", value: $reminderHour, in: 5...22)
                            .onChange(of: reminderHour) { _, _ in Task { await setReminder(true) } }
                    }
                    if let reminderMessage { Text(reminderMessage).font(.footnote).foregroundStyle(.secondary) }
                } header: {
                    Text("Notifications")
                }

                Section("About") {
                    NavigationLink("How your data is used") { PrivacyInfoView() }
                    Button("Replay introduction") { isReplayingIntro = true }
                }

                Section {
                    Button("Sign out") { Task { await model.signOut() } }
                    Button("Delete account", role: .destructive) { isConfirmingDelete = true }
                    if let deleteError { Text(deleteError).font(.footnote).foregroundStyle(.secondary) }
                } footer: {
                    Text("\(model.configuration.appName) \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                }
            }
            .navigationTitle("Settings")
            .fullScreenCover(isPresented: $isReplayingIntro) {
                OnboardingView { _ in isReplayingIntro = false }
            }
            .confirmationDialog("Delete your account?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Delete account and all data", role: .destructive) {
                    Task {
                        do { try await model.deleteAccount() } catch { deleteError = error.localizedDescription }
                    }
                }
            } message: {
                Text("All workouts, food logs and body weights are permanently deleted from this device and the cloud. This can't be undone.")
            }
        }
    }

    private func numberRow(_ label: String, unit: String, value: Int?, onChange: @escaping (Int?) -> Void) -> some View {
        HStack {
            Text(label)
            Spacer()
            TextField("–", text: Binding(
                get: { value.map(String.init) ?? "" },
                set: { onChange(Int($0.filter(\.isNumber)).flatMap { $0 > 0 ? min($0, 20_000) : nil }) }
            ))
            .keyboardType(.numberPad)
            .multilineTextAlignment(.trailing)
            .frame(maxWidth: 100)
            Text(unit).foregroundStyle(.secondary)
        }
    }

    private func setReminder(_ enabled: Bool) async {
        if enabled {
            let ok = await session.reminders.enableDailyReminder(hour: reminderHour, minute: 0)
            reminderEnabled = ok
            reminderMessage = ok ? nil : "Notifications are turned off for this app in Settings."
        } else {
            session.reminders.disableReminder()
            reminderEnabled = false
        }
    }
}

struct PrivacyInfoView: View {
    var body: some View {
        List {
            Section("What we store") {
                Text("Your workouts, sets, food log, body weight and profile – so the app can remember your last performance on any device.")
            }
            Section("Where") {
                Text("On this device first. With an account, also in your private Supabase database, protected by row level security: only you can read your data.")
            }
            Section("Apple Health") {
                Text("Steps, active energy and body weight are read on this device only. They are not uploaded and never used for advertising or analytics.")
            }
            Section("AI") {
                Text("If you use AI food input, only the text you type is sent to Google Gemini through our server. AI never decides your training data or nutrition values.")
            }
            Section("No tracking") {
                Text("No ads and no third-party analytics.")
            }
        }
        .navigationTitle("Privacy")
    }
}
