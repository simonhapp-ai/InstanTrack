import AVFoundation
import Speech
import SwiftUI
import UserNotifications
import InstanTrackKit

/// First run: welcome → goals → every permission at once (never again in the middle of tracking).
struct OnboardingFlow: View {
    enum Step: Int { case welcome, goals, permissions }

    @Environment(AppModel.self) private var model
    @State private var step: Step = {
        switch UIPreview.name {
        case "onboarding-goals": .goals
        case "permissions": .permissions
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
                    model.finishOnboarding(profile: profile, goals: goals)
                }
            }
        }
        .animation(Theme.Motion.step, value: step)
    }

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

private struct GoalsStep: View {
    @Binding var profile: BodyProfile
    @Binding var goals: DailyGoals
    let next: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Dein Tagesziel").font(.largeTitle.weight(.heavy))
                    Text("Fünf Angaben – daraus rechnen wir dein Ziel. Du kannst es jederzeit ändern.")
                        .font(.body).foregroundStyle(.secondary)
                }
                CardSection("Ziel") {
                    SegmentTiles(options: WeightGoal.allCases, title: \.title, selection: $profile.goal)
                }
                CardSection("Du") {
                    SegmentTiles(options: BiologicalSex.allCases, title: \.title, selection: $profile.sex)
                    stepperRow("Alter", value: Binding(get: { Double(profile.age) }, set: { profile.age = Int($0) }), range: 14...99, step: 1, unit: "Jahre")
                    stepperRow("Größe", value: $profile.heightCm, range: 120...220, step: 1, unit: "cm")
                    stepperRow("Gewicht", value: $profile.weightKg, range: 35...250, step: 0.5, unit: "kg", showsDivider: false)
                }
                CardSection("Wie aktiv bist du?") {
                    ForEach(ActivityLevel.allCases, id: \.self) { level in
                        Button { profile.activity = level } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(level.title).font(.headline)
                                Text(level.detail).font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(12)
                        }
                        .buttonStyle(.tile(selected: profile.activity == level))
                    }
                }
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

struct GoalSummaryCard: View {
    let goals: DailyGoals

    var body: some View {
        Card {
            HStack(alignment: .firstTextBaseline) {
                Text(goals.kcal.kcalText).font(.system(size: 40, weight: .heavy, design: .rounded)).foregroundStyle(Theme.kcal)
                Text("kcal am Tag").font(.headline).foregroundStyle(.secondary)
            }
            HStack {
                MacroColumn(title: "Eiweiß", value: goals.protein, goal: nil, color: Theme.protein)
                MacroColumn(title: "Kohlenhydrate", value: goals.carbs, goal: nil, color: Theme.carbs)
                MacroColumn(title: "Fett", value: goals.fat, goal: nil, color: Theme.fat)
            }
            Text("Berechnet mit der Mifflin-St-Jeor-Formel – ein Richtwert, kein medizinischer Rat.")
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
            case .microphone: "Essen einsprechen – erkannt auf deinem iPhone."
            case .notifications: "Erinnerung an deine drei Check-ins, damit die Flammen halten."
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
