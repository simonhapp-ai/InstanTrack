import SwiftUI
import InstanTrackKit

// First run, fast: speak for 20 seconds or tap through 4 steps, then see your strength on the
// body map with concrete start weights – and where every number comes from.

extension OnboardingDraft {
    var quickGoal: OnboardingGoal {
        get { OnboardingGoal(subGoals: subGoals) ?? .muscle }
        // The focus (Oberkörper, Core …) stays when the main goal changes.
        set { goal = newValue.phase; subGoals = newValue.subGoals + subGoals.filter(Self.focusGoals.contains) }
    }

    /// Optional emphasis on top of the main goal.
    static let focusGoals: [SubGoal] = [.upperBody, .legsGlutes, .coreStrength, .posture]

    var daysPerWeek: Int {
        get { min(6, max(2, weekdays.count)) }
        set { weekdays = PlanGenerator.suggestedWeekdays(count: newValue) }
    }

    mutating func setLocation(_ location: TrainingLocation) {
        self.location = location
        equipment = location.defaultEquipment
    }

    /// Takes over everything the voice/text onboarding recognised; unknown fields keep their value.
    mutating func apply(_ profile: OnboardingProfile) {
        if let goal = profile.goal { quickGoal = goal }
        if let experience = profile.experience { self.experience = experience }
        if let location = profile.location { setLocation(location) }
        if let days = profile.daysPerWeek { daysPerWeek = days }
        if let age = profile.age { birthYear = Calendar.current.component(.year, from: .now) - age }
        if let weight = profile.bodyWeightKg { weightKg = weight }
        if !profile.injuries.isEmpty { injuries = profile.injuries }
        if let split = profile.split { self.split = split }
        for goal in profile.focus where !subGoals.contains(goal) { subGoals.append(goal) }
        if !profile.equipment.isEmpty, location != .gym { equipment = Set(profile.equipment) }
        if let minutes = profile.sessionMinutes {
            sessionMinutes = MinutesPicker.choices.min { abs($0 - minutes) < abs($1 - minutes) } ?? minutes
        }
        for benchmark in profile.strengthBenchmarks() {
            benchmarks.removeAll { $0.exerciseId == benchmark.exerciseId }
            benchmarks.append(benchmark)
        }
    }
}

struct QuickOnboardingFlow: View {
    enum Stage: Hashable { case entry, goal, place, anchors, voice, confirm, final }

    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var draft = OnboardingDraft()
    @State private var stage: Stage = .entry
    @State private var history: [Stage] = []
    @State private var speech = SpeechOnboardingService()
    @State private var recognized: OnboardingProfile?
    @State private var isInterpreting = false

    private static let tapPath: [Stage] = [.goal, .place, .anchors, .final]
    private static let voicePath: [Stage] = [.voice, .confirm, .final]

    private var path: [Stage] { history.contains(.voice) || stage == .voice || stage == .confirm ? Self.voicePath : Self.tapPath }

    var body: some View {
        VStack(spacing: 0) {
            if stage != .entry { topBar }
            Group {
                switch stage {
                case .entry:
                    OnboardingEntryView(onVoice: { go(.voice) }, onTap: { go(.goal) },
                                        onDemo: { model.finishOnboarding(draft); model.startDemo() },
                                        onSignIn: { model.wantsSignIn = true })
                case .goal: scroll { GoalExperienceFields(draft: $draft, header: true) }
                case .place: scroll { PlaceRhythmFields(draft: $draft, header: true) }
                case .anchors: scroll { StrengthAnchorsStep(draft: $draft) }
                case .voice:
                    VoiceOnboardingView(speech: speech, isInterpreting: isInterpreting,
                                        onSubmit: interpret, onTypeInstead: { go(.goal) })
                case .confirm: scroll { ConfirmProfileView(draft: $draft, recognized: recognized ?? OnboardingProfile()) }
                case .final: scroll { FinalStrengthStep(draft: $draft) { start() } }
                }
            }
            .frame(maxHeight: .infinity)
            .id(stage)
            .transition(reduceMotion ? .opacity : .asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                                              removal: .move(edge: .leading).combined(with: .opacity)))
            if [.goal, .place, .anchors, .confirm].contains(stage) { bottomBar }
        }
        .background(Theme.background.ignoresSafeArea())
        .onAppear {
            draft.units = Locale.current.measurementSystem == .us ? .lb : .kg
            #if DEBUG
            applyPreviewStage()
            #endif
        }
    }

    // MARK: Chrome

    private var topBar: some View {
        HStack(spacing: 12) {
            Button { back() } label: {
                Image(systemName: "chevron.left").font(.headline.weight(.bold)).frame(width: 44, height: 44)
            }
            .accessibilityLabel("Zurück")
            let index = (path.firstIndex(of: stage) ?? 0) + 1
            ChunkyProgressBar(value: Double(index) / Double(path.count), height: 14)
                .accessibilityElement()
                .accessibilityLabel("Schritt \(index) von \(path.count)")
            if stage == .anchors {
                Button("Überspringen") { go(.final) }.font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
            } else {
                Color.clear.frame(width: 44, height: 44)
            }
        }
        .padding(.horizontal)
        .frame(height: 56)
    }

    private var bottomBar: some View {
        Button(stage == .confirm ? "Passt so" : "Weiter") { next() }
            .buttonStyle(.primary)
            .padding(.horizontal, 20)
            .padding(.bottom, 8)
            .sensoryFeedback(.selection, trigger: stage)
    }

    private func scroll<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        ScrollView {
            content().padding(.horizontal, 20).padding(.vertical, 12)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: Navigation

    private func go(_ next: Stage) {
        withAnimation(reduceMotion ? nil : Theme.Motion.step) {
            history.append(stage)
            stage = next
        }
    }

    private func back() {
        if stage == .voice { speech.reset() }
        withAnimation(reduceMotion ? nil : Theme.Motion.step) {
            stage = history.popLast() ?? .entry
        }
    }

    private func next() {
        guard let index = path.firstIndex(of: stage), index + 1 < path.count else { return }
        go(path[index + 1])
    }

    /// Text → profile: the AI when an account is signed in (text only, ≤ 500 characters),
    /// otherwise – and as fallback – the deterministic on-device parser.
    private func interpret(_ text: String) {
        let input = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(SpeechOnboardingService.maxCharacters))
        guard !input.isEmpty else { return }
        isInterpreting = true
        Task {
            var profile = OnboardingTextParser.parse(input)
            if let gemini = model.session?.gemini, gemini.isAvailable,
               let ai = try? await gemini.parseOnboarding(input, exerciseKeys: ExerciseLibrary.exercises.filter(\.isSelectable).map(\.name)) {
                // The AI answers the basics; split, focus, equipment and time come from the parser.
                profile = ai.filling(from: profile)
            }
            draft.apply(profile)
            recognized = profile
            isInterpreting = false
            go(.confirm)
        }
    }

    private func start() {
        model.finishOnboarding(draft)
        model.startLocal()
    }

    #if DEBUG
    private func applyPreviewStage() {
        guard let name = model.onboardingPreviewStage else { return }
        model.onboardingPreviewStage = nil
        let sample = "Ich bin 31 Jahre alt, wiege 82 Kilo und will Muskeln aufbauen. Ich trainiere seit zwei Jahren viermal pro Woche im Gym. Bankdrücken schaffe ich 80 kg mal 5, Kniebeuge 100 Kilo für 3. Meine Schulter zwickt manchmal."
        switch name {
        case "tap": history = [.entry]; stage = .goal
        case "anchors": history = [.entry, .goal, .place]; stage = .anchors
            draft.benchmarks = [StrengthBenchmark(exerciseId: ExerciseLibrary.exercise(named: "Bench Press")!.id, weight: 75, reps: 6)]
        case "voice": history = [.entry]; stage = .voice
        case "confirm", "final":
            let profile = OnboardingTextParser.parse(sample)
            draft.apply(profile)
            recognized = profile
            history = [.entry, .voice]
            stage = name == "confirm" ? .confirm : .final
            if name == "final" { history.append(.confirm) }
        default: break
        }
    }
    #endif
}

// MARK: - Entry

struct OnboardingEntryView: View {
    let onVoice: () -> Void
    let onTap: () -> Void
    let onDemo: () -> Void
    let onSignIn: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            Spacer(minLength: 8)
            LogoMark().frame(height: 64)
            VStack(alignment: .leading, spacing: 8) {
                Text("Du trainierst.\nWir merken uns alles.").font(.largeTitle.weight(.heavy)).tracking(-0.5)
                Text("In unter einer Minute steht dein Plan – mit Startgewichten für jede Übung.")
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(spacing: 12) {
                Button(action: onVoice) {
                    Label("In 20 Sek. einsprechen", systemImage: "mic.fill")
                }
                .buttonStyle(.primary)
                Text("Erzähl kurz von dir, deinem Ziel, Trainingstagen und bekannten Gewichten – wir richten alles ein.")
                    .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                Button(action: onTap) {
                    Label("Schnell tippen (4 Schritte)", systemImage: "hand.tap.fill")
                }
                .buttonStyle(.chunky(.neutral, size: .large))
            }
            HStack(spacing: 6) {
                Button("Demo testen", action: onDemo)
                Text("·").foregroundStyle(.tertiary)
                Button("Bereits ein Konto? Anmelden", action: onSignIn)
            }
            .font(.footnote.weight(.semibold))
            .frame(maxWidth: .infinity)
            .padding(.bottom, 8)
        }
        .padding(.horizontal, 24)
    }
}

// MARK: - Step 1 & 2 fields (also used on the confirmation screen)

struct GoalExperienceFields: View {
    @Binding var draft: OnboardingDraft
    var header = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if header { StepHeader(eyebrow: "Schritt 1 von 4", title: "Ziel & Erfahrung") }
            Text("Dein Ziel").font(.headline)
            ForEach(OnboardingGoal.allCases) { goal in
                Button { draft.quickGoal = goal } label: {
                    HStack(spacing: 12) {
                        Image(systemName: goal.symbol).font(.title3.weight(.bold)).foregroundStyle(Theme.accent).frame(width: 32)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(goal.displayName).font(.body.weight(.heavy))
                            Text(goal.detail).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Image(systemName: draft.quickGoal == goal ? "checkmark.circle.fill" : "circle")
                            .font(.title3.weight(.bold)).foregroundStyle(draft.quickGoal == goal ? Theme.accent : Theme.border)
                    }
                    .padding(14)
                }
                .buttonStyle(.tile(selected: draft.quickGoal == goal))
                .accessibilityAddTraits(draft.quickGoal == goal ? .isSelected : [])
            }
            BodyWeightGoalFields(draft: $draft)
            Text("Deine Erfahrung").font(.headline).padding(.top, 4)
            HStack(spacing: 8) {
                ForEach(ExperienceLevel.quickChoices, id: \.self) { level in
                    let isSelected = draft.experience.quickName == level.quickName
                    Button { draft.experience = level } label: {
                        Text(level.quickName).font(.subheadline.weight(.heavy)).lineLimit(1).minimumScaleFactor(0.6)
                            .frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(.tile(selected: isSelected, corner: 14))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            FocusPicker(subGoals: $draft.subGoals)
        }
    }
}

/// "Gewicht jetzt" + "Wunschgewicht" – calories and macros are derived from these, so nobody
/// needs to know a calorie target. Both optional.
struct BodyWeightGoalFields: View {
    @Binding var draft: OnboardingDraft

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Dein Körpergewicht (optional)").font(.headline).padding(.top, 4)
            HStack(spacing: 10) {
                weightField("Jetzt", value: $draft.weightKg)
                Image(systemName: "arrow.right").font(.subheadline.weight(.heavy)).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                weightField("Wunsch", value: $draft.targetWeightKg)
            }
            Text("Daraus berechnet die App deine Kalorien und Makros – passend zu Schritten und Training.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func weightField(_ title: String, value: Binding<Double?>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption.weight(.heavy)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                WeightTextField(kilograms: value, unit: draft.units)
                    .font(.title3.weight(.heavy))
                    .accessibilityLabel(title == "Jetzt" ? "Aktuelles Körpergewicht" : "Wunschgewicht")
                Text(draft.units.symbol).font(.subheadline.weight(.bold)).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardSurface()
    }
}

/// Decimal weight entry bound to kilograms; keeps what the user types ("75,").
struct WeightTextField: View {
    @Binding var kilograms: Double?
    let unit: WeightUnit
    @State private var text = ""
    @State private var didLoad = false

    var body: some View {
        TextField("–", text: $text)
            .keyboardType(.decimalPad)
            .monospacedDigit()
            .onChange(of: text) { _, value in
                guard !value.isEmpty else { kilograms = nil; return }
                if let number = Double(value.replacingOccurrences(of: ",", with: ".")) {
                    let kg = unit.toKilograms(number)
                    kilograms = (30...300).contains(kg) ? kg : nil
                }
            }
            .onAppear {
                guard !didLoad else { return }
                didLoad = true
                text = kilograms.map { unit.fromKilograms($0).formatted(.number.precision(.fractionLength(0...1)).locale(DateText.locale)) } ?? ""
            }
    }
}

struct PlaceRhythmFields: View {
    @Binding var draft: OnboardingDraft
    var header = false
    private static let quickInjuries: [Injury] = [.shoulder, .lowerBack, .knee]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if header { StepHeader(eyebrow: "Schritt 2 von 4", title: "Ort & Rhythmus") }
            Text("Wo trainierst du?").font(.headline)
            HStack(spacing: 10) {
                ForEach(TrainingLocation.allCases) { location in
                    Button { draft.setLocation(location) } label: {
                        VStack(spacing: 6) {
                            Image(systemName: location.symbol).font(.title2.weight(.bold)).foregroundStyle(Theme.accent)
                            Text(location.displayName).font(.subheadline.weight(.heavy))
                        }
                        .frame(maxWidth: .infinity, minHeight: 80)
                    }
                    .buttonStyle(.tile(selected: draft.location == location))
                    .accessibilityAddTraits(draft.location == location ? .isSelected : [])
                }
            }
            if draft.location != .gym {
                EquipmentPicker(equipment: $draft.equipment, title: draft.location == .home ? "Was hast du zuhause?" : "Was gibt es dort?")
            }
            Text("Trainingstage pro Woche").font(.headline)
            HStack(spacing: 8) {
                ForEach(2...6, id: \.self) { days in
                    Button { draft.daysPerWeek = days } label: {
                        Text("\(days)").font(.title3.weight(.heavy)).frame(maxWidth: .infinity, minHeight: 46)
                    }
                    .buttonStyle(.tile(selected: draft.daysPerWeek == days, corner: 14))
                    .accessibilityLabel("\(days) Tage pro Woche")
                }
            }
            MinutesPicker(minutes: $draft.sessionMinutes)
            SplitPicker(split: $draft.split, days: draft.weekdays.count)
            Text("Einschränkungen (optional)").font(.headline)
            FlowLayout(spacing: 8) {
                ChoiceChip(title: "Keine", isSelected: draft.injuries.isEmpty) { draft.injuries = [] }
                ForEach(Self.quickInjuries) { injury in
                    ChoiceChip(title: injury.displayName, isSelected: draft.injuries.contains(injury)) {
                        if draft.injuries.contains(injury) { draft.injuries.removeAll { $0 == injury } } else { draft.injuries.append(injury) }
                    }
                }
            }
        }
    }
}

// MARK: - Step 3: strength anchors

struct StrengthAnchorsStep: View {
    @Binding var draft: OnboardingDraft
    static let anchors = ["Bench Press", "Squat", "Lat Pulldown"]

    var body: some View {
        let profile = draft.strengthProfile()
        VStack(alignment: .leading, spacing: 16) {
            StepHeader(eyebrow: "Schritt 3 von 4 · optional", title: "Deine Kraft-Anker",
                       message: "Kennst du einen Satz, den du sauber schaffst? Schon ein Wert überträgt sich auf alle verwandten Übungen.")
            ForEach(Self.anchors.compactMap(ExerciseLibrary.exercise(named:))) { exercise in
                AnchorRow(exercise: exercise, unit: draft.units, benchmark: binding(for: exercise))
            }
            Card {
                SectionLabel("Live-Kraftprofil")
                StrengthPreview(profile: profile)
                Text(profile.measuredDomainCount == 0 ? "Noch geschätzt aus deiner Erfahrung."
                     : "Aus \(profile.measuredDomainCount) Wert(en) abgeleitet – der Rest ist geschätzt.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .animation(Theme.Motion.focus, value: draft.benchmarks)
        }
    }

    private func binding(for exercise: ExerciseDefinition) -> Binding<StrengthBenchmark?> {
        Binding(
            get: { draft.benchmarks.first { $0.exerciseId == exercise.id } },
            set: { value in
                draft.benchmarks.removeAll { $0.exerciseId == exercise.id }
                if let value { draft.benchmarks.append(value) }
            }
        )
    }
}

/// "Weiß ich" → weight and reps with quick steppers.
struct AnchorRow: View {
    let exercise: ExerciseDefinition
    let unit: WeightUnit
    @Binding var benchmark: StrengthBenchmark?

    var body: some View {
        Card {
            HStack {
                Text(exercise.title).font(.headline)
                Spacer()
                Toggle("Weiß ich", isOn: Binding(
                    get: { benchmark != nil },
                    set: { on in benchmark = on ? StrengthBenchmark(exerciseId: exercise.id, weight: defaultWeight, reps: 8) : nil }
                ))
                .labelsHidden()
                .tint(Theme.accent)
                .accessibilityLabel("\(exercise.title) eintragen")
            }
            if let current = benchmark {
                HStack(spacing: 10) {
                    stepper(value: SetFormatter.weight(current.weight, unit: unit), label: unit.symbol,
                            minus: { update { $0.weight = max(exercise.weightStep, $0.weight - 2.5) } },
                            plus: { update { $0.weight += 2.5 } })
                    stepper(value: "\(current.reps)", label: "Wdh.",
                            minus: { update { $0.reps = max(1, $0.reps - 1) } },
                            plus: { update { $0.reps = min(20, $0.reps + 1) } })
                }
            }
        }
    }

    private var defaultWeight: Double {
        switch exercise.name {
        case "Squat": 60
        case "Lat Pulldown": 50
        default: 50
        }
    }

    private func update(_ change: (inout StrengthBenchmark) -> Void) {
        guard var value = benchmark else { return }
        change(&value)
        benchmark = value
    }

    private func stepper(value: String, label: String, minus: @escaping () -> Void, plus: @escaping () -> Void) -> some View {
        HStack(spacing: 4) {
            Button(action: minus) { Image(systemName: "minus").font(.headline.weight(.heavy)).foregroundStyle(Theme.accent).frame(width: 38, height: 38) }
                .buttonStyle(.tile(corner: 12)).accessibilityLabel("\(label) verringern")
            VStack(spacing: 0) {
                Text(value).font(.title3.weight(.heavy)).monospacedDigit().contentTransition(.numericText())
                Text(label).font(.caption2.weight(.bold)).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            Button(action: plus) { Image(systemName: "plus").font(.headline.weight(.heavy)).foregroundStyle(Theme.accent).frame(width: 38, height: 38) }
                .buttonStyle(.tile(corner: 12)).accessibilityLabel("\(label) erhöhen")
        }
        .padding(6)
        .background(Theme.background, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

// MARK: - Voice

struct VoiceOnboardingView: View {
    let speech: SpeechOnboardingService
    let isInterpreting: Bool
    let onSubmit: (String) -> Void
    let onTypeInstead: () -> Void
    @State private var typed = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let hints = ["Ziel", "Trainingstage", "Gym/Home", "Bekannte Gewichte", "Verletzungen"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                StepHeader(eyebrow: "Sprach-Onboarding", title: "Erzähl kurz von dir",
                           message: "Etwa 20 Sekunden reichen. Zum Beispiel: „Ich bin 31, will Muskeln aufbauen, trainiere 4× im Gym, Bankdrücken 80 kg × 5.“")
                FlowLayout(spacing: 6) {
                    ForEach(hints, id: \.self) { hint in
                        Text(hint).font(.caption.weight(.heavy)).padding(.horizontal, 10).padding(.vertical, 6)
                            .background(Theme.accentSoft, in: Capsule()).foregroundStyle(Theme.accent)
                    }
                }
                switch speech.state {
                case .denied, .unavailable:
                    typingFallback
                default:
                    recorder
                }
            }
            .padding(.horizontal, 20).padding(.vertical, 12)
        }
        .onDisappear { speech.stop() }
    }

    private var recorder: some View {
        VStack(spacing: 18) {
            ZStack {
                if speech.isListening && !reduceMotion {
                    Circle().fill(Theme.accent.opacity(0.15))
                        .frame(width: 150 + CGFloat(speech.levels.last ?? 0) * 70, height: 150 + CGFloat(speech.levels.last ?? 0) * 70)
                        .animation(.easeOut(duration: 0.12), value: speech.levels.last)
                }
                Button {
                    if speech.isListening { speech.stop() } else { Task { await speech.start() } }
                } label: {
                    Image(systemName: speech.isListening ? "stop.fill" : "mic.fill").font(.system(size: 38, weight: .heavy))
                }
                .buttonStyle(.chunkyCircle(diameter: 120))
                .accessibilityLabel(speech.isListening ? "Aufnahme beenden" : "Aufnahme starten")
            }
            .frame(maxWidth: .infinity, minHeight: 200)
            Waveform(levels: speech.levels, active: speech.isListening)
                .frame(height: 40)
            Card {
                HStack {
                    SectionLabel(speech.isListening ? "Ich höre zu …" : "Dein Text")
                    Spacer()
                    Text("\(speech.finalText.count)/\(SpeechOnboardingService.maxCharacters)")
                        .font(.caption.monospacedDigit()).foregroundStyle(.tertiary)
                }
                Text(speech.transcript.isEmpty ? "Tippe auf das Mikrofon und leg los." : speech.transcript)
                    .font(.body).foregroundStyle(speech.transcript.isEmpty ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .animation(.default, value: speech.transcript)
                Label(speech.isOnDevice ? "Auf dem Gerät erkannt – Audio wird nie hochgeladen."
                      : "Audio wird nie hochgeladen.", systemImage: "lock.fill")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button {
                speech.stop()
                onSubmit(speech.finalText)
            } label: {
                if isInterpreting { ProgressView().tint(.white) } else { Text("Fertig – auswerten") }
            }
            .buttonStyle(.primary)
            .disabled(speech.finalText.count < 3 || isInterpreting)
            Button("Lieber Schritt für Schritt tippen", action: onTypeInstead)
                .font(.footnote.weight(.semibold)).frame(maxWidth: .infinity)
        }
    }

    private var typingFallback: some View {
        VStack(alignment: .leading, spacing: 12) {
            Card {
                Label(speech.state == .denied ? "Kein Zugriff aufs Mikrofon oder die Spracherkennung."
                      : "Die Spracherkennung ist gerade nicht verfügbar.", systemImage: "mic.slash.fill")
                    .font(.subheadline.weight(.semibold))
                Text("Schreib es einfach – die App versteht denselben Text.").font(.footnote).foregroundStyle(.secondary)
            }
            TextField("Ich bin 31, will Muskeln aufbauen, trainiere 4× im Gym …", text: $typed, axis: .vertical)
                .lineLimit(4...8)
                .padding(12)
                .cardSurface(corner: 14)
                .onChange(of: typed) { _, value in
                    if value.count > SpeechOnboardingService.maxCharacters { typed = String(value.prefix(SpeechOnboardingService.maxCharacters)) }
                }
            Button("Auswerten") { onSubmit(typed) }
                .buttonStyle(.primary)
                .disabled(typed.trimmingCharacters(in: .whitespaces).count < 3 || isInterpreting)
            Button("Lieber Schritt für Schritt tippen", action: onTypeInstead)
                .font(.footnote.weight(.semibold)).frame(maxWidth: .infinity)
        }
    }
}

/// Calm bars in brand orange; flat when idle.
struct Waveform: View {
    let levels: [Double]
    let active: Bool

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                Capsule()
                    .fill(active ? Theme.accent : Theme.border)
                    .frame(width: 5, height: max(5, CGFloat(active ? level : 0) * 40))
            }
        }
        .frame(maxWidth: .infinity)
        .animation(.easeOut(duration: 0.12), value: levels)
        .accessibilityHidden(true)
    }
}

// MARK: - Confirmation

struct ConfirmProfileView: View {
    @Binding var draft: OnboardingDraft
    let recognized: OnboardingProfile

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            StepHeader(eyebrow: "\(recognized.recognizedCount) Angaben erkannt", title: "Habe ich dich richtig verstanden?",
                       message: "Tippe auf alles, was nicht stimmt. Nicht Erkanntes ist vorausgewählt und änderbar.")
            if let age = draft.age {
                facts(age: age)
            }
            GoalExperienceFields(draft: $draft)
            PlaceRhythmFields(draft: $draft)
            if !draft.benchmarks.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Erkannte Gewichte").font(.headline)
                    ForEach(draft.benchmarks) { benchmark in
                        if let exercise = ExerciseLibrary.exercise(id: benchmark.exerciseId) {
                            AnchorRow(exercise: exercise, unit: draft.units, benchmark: Binding(
                                get: { draft.benchmarks.first { $0.exerciseId == exercise.id } },
                                set: { value in
                                    draft.benchmarks.removeAll { $0.exerciseId == exercise.id }
                                    if let value { draft.benchmarks.append(value) }
                                }
                            ))
                        }
                    }
                }
            }
        }
    }

    private func facts(age: Int) -> some View {
        HStack(spacing: 8) {
            fact("\(age) Jahre", "person.fill")
            if let weight = draft.weightKg { fact("\(SetFormatter.weight(weight, unit: draft.units)) \(draft.units.symbol)", "scalemass.fill") }
        }
    }

    private func fact(_ text: String, _ symbol: String) -> some View {
        Label(text, systemImage: symbol).font(.subheadline.weight(.heavy))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .chunky(.selected, corner: 12, lip: 3)
    }
}

// MARK: - Final: live strength profile

struct FinalStrengthStep: View {
    @Binding var draft: OnboardingDraft
    let onStart: () -> Void
    @Environment(AppModel.self) private var model
    @State private var healthStatus: String?
    @State private var editing: MuscleGroup?

    var body: some View {
        let profile = draft.strengthProfile()
        VStack(alignment: .leading, spacing: 18) {
            StepHeader(eyebrow: "Dein Kraftprofil", title: "So stark bist du heute",
                       message: "Tippe auf einen Muskel: Level und ein konkretes Startgewicht – auch für Übungen, die du noch nie gemacht hast.")
            StrengthBodyMap(profile: profile, unit: draft.units, onEdit: { editing = $0 })
            StrengthExamples(profile: profile, unit: draft.units)
            StrengthExplanationCard(profile: profile, benchmarks: draft.benchmarks, experience: draft.experience,
                                    bodyWeightKnown: draft.weightKg != nil, hasAge: draft.age != nil, unit: draft.units)
            WeekPlanSummary(plan: PlanGenerator.generate(draft.planRequest, userId: UUID()), goals: draft.subGoals)
            if model.health.isAvailable {
                Card {
                    HStack(spacing: 12) {
                        Image(systemName: "heart.fill").font(.title3).foregroundStyle(Theme.negative)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Schritte & Schlaf (optional)").font(.headline)
                            Text(healthStatus ?? "Nur diese zwei Werte, sie bleiben auf deinem Gerät.").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(draft.wantsHealth ? "Verbunden" : "Verbinden") {
                            Task {
                                do {
                                    try await model.health.requestAuthorization()
                                    draft.wantsHealth = true
                                    model.analytics.track(.healthkitConnected)
                                    healthStatus = "Verbunden – jederzeit in der Health-App änderbar."
                                } catch {
                                    healthStatus = "Apple Health konnte nicht verbunden werden."
                                }
                            }
                        }
                        .buttonStyle(.secondary)
                        .disabled(draft.wantsHealth)
                    }
                }
            }
            Button(action: onStart) {
                Label("Meinen Plan starten", systemImage: "bolt.fill")
            }
            .buttonStyle(.primary)
            Text("Alles wird zuerst auf deinem Gerät gespeichert. Ein Konto kannst du später im Profil anlegen.")
                .font(.caption).foregroundStyle(.secondary).frame(maxWidth: .infinity).multilineTextAlignment(.center)
        }
        .sheet(item: $editing) { muscle in
            MuscleStrengthEditor(muscle: muscle, unit: draft.units, benchmarks: draft.benchmarks, bodyWeight: draft.weightKg,
                                 profileFor: { benchmarks, weight in
                                     var preview = draft
                                     preview.benchmarks = benchmarks
                                     preview.weightKg = weight
                                     return preview.strengthProfile()
                                 },
                                 onSave: { benchmarks, weight in
                                     draft.benchmarks = benchmarks
                                     draft.weightKg = weight
                                 })
        }
    }
}

/// The 2D body map in strength mode; tapping a muscle opens the in-map bubble (share of the
/// biological limit, main exercises with start weights, edit button).
struct StrengthBodyMap: View {
    let profile: StrengthProfile
    let unit: WeightUnit
    var insight: ((MuscleGroup) -> MuscleInsight?)? = nil
    var onEdit: ((MuscleGroup) -> Void)? = nil
    @State private var selected: MuscleGroup?

    var body: some View {
        let tiers = Dictionary(uniqueKeysWithValues: MuscleGroup.allCases.map {
            ($0, StrengthTier(level: StrengthMap.level(for: $0, profile: profile)).intensity)
        })
        VStack(spacing: 12) {
            Card {
                BodyMapView(mode: .strengthProfile, values: tiers, selected: $selected, height: 400,
                            insight: insight ?? { MuscleInsight.make($0, profile: profile, unit: unit) },
                            onEdit: onEdit)
            }
            .sensoryFeedback(.selection, trigger: selected)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(MuscleGroup.allCases) { muscle in
                        ChoiceChip(title: muscle.displayName, isSelected: selected == muscle) {
                            withAnimation(Theme.Motion.focus) { selected = selected == muscle ? nil : muscle }
                        }
                    }
                }
            }
        }
    }
}

/// Concrete start weights for typical exercises – the proof that the profile works.
struct StrengthExamples: View {
    let profile: StrengthProfile
    let unit: WeightUnit

    var body: some View {
        let display = WeightDisplay(unit: unit)
        Card {
            SectionLabel("Deine Startgewichte – auch für Neues")
            ForEach([MuscleGroup.chest, .back, .quads, .shoulders], id: \.self) { muscle in
                if let example = StrengthMap.example(for: muscle, profile: profile) {
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(example.exercise.title).font(.subheadline.weight(.semibold))
                            Text(example.source.displayName).font(.caption2).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text("≈ \(display.load(example.weight, exercise: example.exercise)) × \(example.reps)")
                            .font(.subheadline.weight(.heavy)).monospacedDigit().foregroundStyle(Theme.accent)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
    }
}

/// "Woher kommen deine Werte?" – how the inputs became the profile (onboarding + profile).
struct StrengthExplanationCard: View {
    let profile: StrengthProfile
    let benchmarks: [StrengthBenchmark]
    let experience: ExperienceLevel?
    let bodyWeightKnown: Bool
    let hasAge: Bool
    let unit: WeightUnit

    var body: some View {
        Card {
            HStack {
                SectionLabel("Woher kommen deine Werte?")
                Spacer()
                Image(systemName: "questionmark.circle.fill").foregroundStyle(Theme.accent)
            }
            let lines = StrengthMap.propagationLines(benchmarks: benchmarks, unit: unit)
            if lines.isEmpty {
                row("sparkles", "Noch keine Bestwerte: geschätzt aus deiner Erfahrung (\(experience?.quickName ?? "Einsteiger"))"
                    + (bodyWeightKnown ? " und deinem Körpergewicht." : " und einem Standard-Körpergewicht."))
            } else {
                ForEach(lines, id: \.self) { row("arrow.triangle.branch", $0) }
            }
            row("list.number", "Reihenfolge: dein Training → deine Angaben → Schätzung. Nach den ersten Sätzen rechnet die App mit deinem echten Training.")
            Divider()
            HStack {
                Text("Fitness-Fundament").font(.subheadline.weight(.semibold))
                Spacer()
                Text(profile.level.displayName).font(.subheadline.weight(.heavy)).foregroundStyle(Theme.accent)
            }
            if let cardio = profile.endurance.cardioLevel {
                HStack {
                    Text("Ausdauer").font(.subheadline.weight(.semibold))
                    Spacer()
                    Text(cardio.displayName).font(.subheadline.weight(.heavy))
                }
            }
            Text(hasAge ? "Bio-Alter (Richtwert): mit 5 kurzen Fragen im Profil – nur eine grobe Orientierung."
                 : "Alle Werte sind Startpunkte – jeder ist im Training mit einem Tipp änderbar.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func row(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent).frame(width: 22)
            Text(text).font(.subheadline).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

/// Profile → "Woher kommen deine Werte?": the same body map and explanation with live data.
struct StrengthOriginView: View {
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @State private var editing: MuscleGroup?

    var body: some View {
        let profile = workout.strengthProfile
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                StrengthBodyMap(profile: profile, unit: session.profile.units,
                                insight: { MuscleInsight.make($0, workout: workout, session: session, stats: nil) },
                                onEdit: { editing = $0 })
                StrengthExamples(profile: profile, unit: session.profile.units)
                StrengthExplanationCard(profile: profile, benchmarks: session.profile.strengthBenchmarks ?? [],
                                        experience: session.profile.experience, bodyWeightKnown: !session.profiles.bodyWeights().isEmpty,
                                        hasAge: session.profile.birthYear != nil, unit: session.profile.units)
            }
            .padding()
        }
        .background(Theme.background)
        .navigationTitle("Woher kommen deine Werte?")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { SessionMuscleEditor(muscle: $0).environment(session).environment(workout) }
    }
}
