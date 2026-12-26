import AVFoundation
import Speech
import SwiftUI
import UserNotifications
import InstanTrackKit

/// First run: welcome → goals → every permission at once (never again in the middle of tracking) → account, then the one question about the AI.
struct OnboardingFlow: View {
    enum Step: Int { case welcome, goals, permissions, account, ai }

    @Environment(AppModel.self) private var model
    @State private var step: Step = {
        switch UIPreview.name {
        case "onboarding-goals": .goals
        case "permissions": .permissions
        case "onboarding-account": .account
        case "onboarding-ai": .ai
        default: .welcome
        }
    }()
    @State private var profile = BodyProfile()
    @State private var goals = GoalCalculator.goals(for: BodyProfile())

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()
            switch step {
            case .welcome: WelcomeStep { advance(to: .goals) }
            case .goals: GoalsStep(profile: $profile, goals: $goals) { advance(to: .permissions) }
            case .permissions:
                PermissionsStep {
                    model.markPermissionsAsked()
                    if model.canUseAccounts, model.account == nil { advance(to: .account) } else { finish() }
                }
            // The question normally comes inside the sign-in sheet; here only if that was closed too early.
            case .account: AccountStep { if model.needsAIAnswer { advance(to: .ai) } else { finish() } }
            case .ai: AIConsentPage(done: finish)
            }
        }
        .animation(Theme.Motion.step, value: step)
    }

    private func finish() { model.finishOnboarding(profile: profile, goals: goals) }

    private func advance(to next: Step) {
        withAnimation(Theme.Motion.step) { step = next }
    }
}

struct LogoMark: View {
    var size: CGFloat = 96

    var body: some View {
        // The app icon as a card: white face, 2 pt outline, darker bottom edge – the logo inside.
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(Theme.tealEdge).offset(y: size * 0.05)
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).fill(Color.white)
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous).strokeBorder(Theme.teal.opacity(0.35), lineWidth: 2)
            Image("Logo").resizable().scaledToFit().padding(size * 0.15)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct WelcomeStep: View {
    let next: () -> Void
    @State private var legal: LegalSheet.Page?

    var body: some View {
        VStack(spacing: 22) {
            Spacer()
            LogoMark(size: 112)
            VStack(spacing: 8) {
                Text("InstanTrack").font(.largeTitle.weight(.heavy))
                Text("Foto, Barcode oder einfach sagen –\nund dein Essen ist eingetragen.")
                    .font(.title3.weight(.semibold)).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            HStack(spacing: 10) {
                IconTile(symbol: "camera.fill", tint: Theme.accent, size: 54)
                IconTile(symbol: "barcode.viewfinder", tint: Theme.teal, size: 54)
                IconTile(symbol: "mic.fill", tint: Theme.fat, size: 54)
                IconTile(symbol: "flame.fill", tint: Theme.flame, size: 54)
            }
            Spacer()
            Button("Los geht's", action: next).buttonStyle(.primary)
            Text("Kostenlos. Dein Tagebuch bleibt auf deinem iPhone.").font(.footnote).foregroundStyle(.secondary)
            HStack(spacing: 18) {
                Button("Datenschutz") { legal = .privacy }
                Button("Impressum") { legal = .impressum }
            }
            .font(.footnote.weight(.bold))
        }
        .padding(24)
        .sheet(item: $legal) { LegalSheet(page: $0) }
    }
}

/// Account last: the AI and friends need it. The diary does not, so there is always a way without (App Store guideline 5.1.1).
private struct AccountStep: View {
    @Environment(AppModel.self) private var model
    let done: () -> Void
    @State private var showSignIn = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Zum Schluss:\ndein Konto").font(.largeTitle.weight(.heavy))
                Text("Kostenlos und dasselbe wie in InstanTrain.").foregroundStyle(.secondary)
            }
            Card {
                row("sparkles", Theme.accent, "KI für Fotos und Sprache", "Erkennt dein Essen und schätzt die Mengen.")
                row("person.2.fill", Theme.teal, "Freunde und Gruppen", "Schickt euch eure Check-ins.")
                row("flame.fill", Theme.flame, "Flammen und Track Score", "Sammelt sie zusammen, Tag für Tag.")
            }
            Spacer()
            Button("Anmelden oder Konto erstellen") { showSignIn = true }.buttonStyle(.primary)
            Button("Ohne Konto weiter", action: done)
                .font(.subheadline.weight(.bold)).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 44)
        }
        .padding(24)
        .sheet(isPresented: $showSignIn, onDismiss: { if model.account != nil { done() } }) { SignInSheet() }
        // Confirmed by the link in the e-mail while no sheet was open.
        .onChange(of: model.account != nil) { _, signedIn in if signedIn, !showSignIn { done() } }
    }

    private func row(_ symbol: String, _ tint: Color, _ title: String, _ text: String) -> some View {
        HStack(spacing: 14) {
            IconTile(symbol: symbol, tint: tint, size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline)
                Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct GoalsStep: View {
    @Binding var profile: BodyProfile
    @Binding var goals: DailyGoals
    let next: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Dein Tagesziel").font(.largeTitle.weight(.heavy))
                    Text("Ein paar Angaben – daraus schätzen wir deinen Grundbedarf. Deine Schritte und dein Sport erhöhen das Ziel dann jeden Tag von selbst.")
                        .font(.body).foregroundStyle(.secondary)
                }
                BodyProfileFields(profile: $profile)
                GoalSummaryCard(goals: goals)
            }
            .padding(20)
        }
        .safeAreaInset(edge: .bottom) {
            Button("Weiter", action: next).buttonStyle(.primary).padding(.horizontal, 20).padding(.bottom, 8)
                .background(Theme.background)
        }
        .onChange(of: profile) { _, new in goals = GoalCalculator.goals(for: new) }
    }
}

struct GoalSummaryCard: View {
    let goals: DailyGoals

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text(goals.kcal.kcalText).font(.system(size: 40, weight: .heavy, design: .rounded)).foregroundStyle(Theme.kcal)
                Text("kcal Grundziel").font(.headline).foregroundStyle(.secondary)
            }
            HStack {
                MacroColumn(title: "Eiweiß", value: goals.protein, goal: nil, color: Theme.protein)
                MacroColumn(title: "Kohlenhydrate", value: goals.carbs, goal: nil, color: Theme.carbs)
                MacroColumn(title: "Fett", value: goals.fat, goal: nil, color: Theme.fat)
            }
            Label("Schritte und Sport kommen jeden Tag dazu.", systemImage: "plus.circle.fill")
                .font(.caption.weight(.bold)).foregroundStyle(Theme.activity)
            Text("Geschätzt mit der Mifflin-St-Jeor-Formel – ein Richtwert, kein medizinischer Rat.")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }
}

/// Every permission on one screen, asked one after another with a single tap.
struct PermissionsStep: View {
    enum Item: CaseIterable, Identifiable {
        case camera, microphone, notifications, health
        var id: Self { self }

        var title: String {
            switch self {
            case .camera: "Kamera"
            case .microphone: "Mikrofon & Sprache"
            case .notifications: "Mitteilungen"
            case .health: "Apple Health"
            }
        }

        var reason: String {
            switch self {
            case .camera: "Essen fotografieren und Barcodes scannen."
            case .microphone: "Essen einsprechen statt tippen."
            case .notifications: "Erinnerung an Frühstück, Mittag und Abend – nur solange noch etwas fehlt."
            case .health: "Schritte, aktive Kalorien und Workouts im Tagebuch."
            }
        }

        var symbol: String {
            switch self {
            case .camera: "camera.fill"
            case .microphone: "mic.fill"
            case .notifications: "bell.badge.fill"
            case .health: "heart.fill"
            }
        }

        var tint: Color {
            switch self {
            case .camera: Theme.accent
            case .microphone: Theme.fat
            case .notifications: Theme.flame
            case .health: Theme.teal
            }
        }
    }

    let done: () -> Void
    @State private var granted: [Item: Bool] = [:]
    @State private var asking = false
    @State private var finished = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Einmal erlauben,\ndann nie wieder fragen").font(.largeTitle.weight(.heavy))
                Text("Damit Tracken später nur ein Tipp ist, fragen wir alles jetzt – nicht mitten im Essen.")
                    .foregroundStyle(.secondary)
            }
            Card {
                ForEach(Item.allCases) { item in
                    HStack(spacing: 14) {
                        IconTile(symbol: item.symbol, tint: item.tint, size: 46)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.title).font(.headline)
                            Text(item.reason).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 4)
                        statusIcon(granted[item])
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Spacer()
            if finished {
                Button("Los geht's", action: done).buttonStyle(.primary)
            } else {
                Button(asking ? "Einen Moment …" : "Alles erlauben") { Task { await askAll() } }
                    .buttonStyle(.primary)
                    .disabled(asking)
                Button("Später in den Einstellungen", action: done)
                    .font(.subheadline.weight(.bold)).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
        .padding(24)
    }

    @ViewBuilder
    private func statusIcon(_ value: Bool?) -> some View {
        switch value {
        case true?: Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Theme.teal)
        case false?: Image(systemName: "xmark.circle.fill").font(.title2).foregroundStyle(.secondary)
        case nil: Image(systemName: "circle").font(.title2).foregroundStyle(Theme.border)
        }
    }

    /// The callback arrives on a background queue – never main-actor isolated (Swift 6 would trap).
    nonisolated private static func requestSpeech() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
    }

    private func askAll() async {
        asking = true
        defer { asking = false; finished = true }
        if UIPreview.name != nil { return }
        granted[.camera] = await AVCaptureDevice.requestAccess(for: .video)
        let speech = await Self.requestSpeech()
        let microphone = await AVAudioApplication.requestRecordPermission()
        granted[.microphone] = speech && microphone
        granted[.notifications] = await Reminders.requestAndSchedule()
        granted[.health] = await HealthService.shared.requestAuthorization()
    }
}
