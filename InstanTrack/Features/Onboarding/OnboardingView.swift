import SwiftUI
import InstanTrackKit

/// First-launch introduction. Three short pages that *show* the core loop
/// (last time → one tap → switch with an estimate), then two quick choices.
/// No account questions, no permissions – Health access is asked in context later.
struct OnboardingView: View {
    /// Called with the chosen preferences when the user finishes.
    let onFinish: (OnboardingPreferences) -> Void

    @State private var page = 0
    @State private var preferences = OnboardingPreferences.load()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let pageCount = 4

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Spacer()
                if page < pageCount - 1 {
                    Button("Skip") { go(to: pageCount - 1) }
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 20)
                        .frame(minHeight: 44)
                }
            }
            .frame(height: 44)

            TabView(selection: $page) {
                OnboardingPage(
                    eyebrow: "Training continuity",
                    title: "You train.\nWe remember everything.",
                    message: "Open an exercise and last time is already there – weights, reps and a sensible next step."
                ) { LastTimeIllustration(isActive: page == 0) }
                    .tag(0)

                OnboardingPage(
                    eyebrow: "Fast logging",
                    title: "One tap per set.",
                    message: "Today's set is prepared for you. Tap to log it, the next one is ready right away – even offline."
                ) { OneTapIllustration() }
                    .tag(1)

                OnboardingPage(
                    eyebrow: "Switching exercises",
                    title: "Machine taken?\nJust switch.",
                    message: "Pick an alternative and get a starting weight. It's always marked as an estimate – and always yours to change."
                ) { SwitchIllustration(isActive: page == 2) }
                    .tag(2)

                PreferencesPage(preferences: $preferences)
                    .tag(3)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .animation(reduceMotion ? nil : .spring(response: 0.6, dampingFraction: 0.85), value: page)

            PageIndicator(count: pageCount, current: page)
                .padding(.bottom, 20)

            Button {
                if page < pageCount - 1 {
                    go(to: page + 1)
                } else {
                    preferences.save()
                    onFinish(preferences)
                }
            } label: {
                Text(page < pageCount - 1 ? "Continue" : "Get started")
                    .contentTransition(.opacity)
            }
            .buttonStyle(.primary)
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            .sensoryFeedback(.selection, trigger: page)
        }
        .background(Theme.background.ignoresSafeArea())
    }

    private func go(to index: Int) {
        if reduceMotion {
            page = index
        } else {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.85)) { page = index }
        }
    }
}

/// Choices made during onboarding, applied to a *new* profile (sign-up or demo).
struct OnboardingPreferences: Equatable {
    var units: WeightUnit = .kg
    var goal: GoalPhase = .maintenance

    private static let unitsKey = "onboarding.units"
    private static let goalKey = "onboarding.goal"
    static let completedKey = "onboarding.completed.v1"

    static func load(from defaults: UserDefaults = .standard) -> OnboardingPreferences {
        let localeUsesMetric = Locale.current.measurementSystem != .us
        return OnboardingPreferences(
            units: defaults.string(forKey: unitsKey).flatMap(WeightUnit.init(rawValue:)) ?? (localeUsesMetric ? .kg : .lb),
            goal: defaults.string(forKey: goalKey).flatMap(GoalPhase.init(rawValue:)) ?? .maintenance
        )
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(units.rawValue, forKey: Self.unitsKey)
        defaults.set(goal.rawValue, forKey: Self.goalKey)
    }
}

// MARK: - Page scaffold

private struct OnboardingPage<Illustration: View>: View {
    let eyebrow: String
    let title: String
    let message: String
    @ViewBuilder let illustration: Illustration

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                illustration
                    .frame(maxWidth: .infinity)
                    .frame(minHeight: 280)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text("Example: \(eyebrow)"))

                VStack(alignment: .leading, spacing: 10) {
                    Text(eyebrow.uppercased())
                        .font(.caption.weight(.semibold))
                        .tracking(0.8)
                        .foregroundStyle(Theme.accent)
                    Text(title)
                        .font(.system(.largeTitle, design: .default, weight: .bold))
                        .tracking(-0.5)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(message)
                        .font(.body)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 4)
            }
            .padding(.horizontal, 24)
            .padding(.top, 8)
        }
        .scrollBounceBehavior(.basedOnSize)
    }
}

private struct PageIndicator: View {
    let count: Int
    let current: Int

    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { index in
                Capsule()
                    .fill(index == current ? Theme.accent : Color.secondary.opacity(0.3))
                    .frame(width: index == current ? 24 : 8, height: 8)
                    .animation(.spring(response: 0.5, dampingFraction: 0.75), value: current)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \(current + 1) of \(count)")
    }
}

// MARK: - Illustrations (real UI pieces, not stock art)

/// The "LAST TIME" block assembling itself set by set.
private struct LastTimeIllustration: View {
    let isActive: Bool
    @State private var visibleSets = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let sets = ["80 × 10", "80 × 9", "75 × 10"]

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                Text("Bench Press").font(.title2.bold())
                Spacer()
                Text("Chest").font(.subheadline).foregroundStyle(.secondary)
            }
            HStack {
                Text("LAST TIME").font(.caption.weight(.semibold)).tracking(0.6).foregroundStyle(.secondary)
                Spacer()
                Text("12 Nov").font(.caption).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                ForEach(Array(sets.enumerated()), id: \.offset) { index, text in
                    Text(text)
                        .font(.title3.weight(.semibold)).monospacedDigit()
                        .padding(.horizontal, 10).padding(.vertical, 7)
                        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .opacity(index < visibleSets ? 1 : 0)
                        .offset(y: index < visibleSets ? 0 : 12)
                }
            }
            Divider()
            HStack(spacing: 10) {
                Image(systemName: "arrow.up.right")
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(Theme.accent, in: Circle())
                VStack(alignment: .leading, spacing: 1) {
                    Text("Suggestion").font(.caption).foregroundStyle(.secondary)
                    Text("82.5 × 8–10").font(.headline).monospacedDigit()
                }
            }
            .opacity(visibleSets >= sets.count ? 1 : 0.25)
        }
        .padding(20)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.top, 24)
        .onAppear(perform: reveal)
        .onChange(of: isActive) { _, active in if active { reveal() } }
    }

    private func reveal() {
        guard visibleSets < sets.count else { return }
        if reduceMotion {
            visibleSets = sets.count
            return
        }
        for index in 0...sets.count {
            withAnimation(.spring(response: 0.5, dampingFraction: 0.8).delay(0.15 + Double(index) * 0.18)) {
                visibleSets = index + 1
            }
        }
    }
}

/// A working miniature of the Complete button – tap it.
private struct OneTapIllustration: View {
    @State private var completed = 0
    private let planned = 3

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Text("TODAY").font(.caption.weight(.semibold)).tracking(0.6).foregroundStyle(.secondary)
                Spacer()
                Text("Set \(min(completed + 1, planned)) of \(planned)")
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .contentTransition(.numericText())
            }
            HStack(spacing: 12) {
                valueBox("82.5", label: "kg")
                valueBox("10", label: "reps")
            }
            Button {
                withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) {
                    completed = completed >= planned ? 0 : completed + 1
                }
            } label: {
                Label(completed >= planned ? "All sets done · tap to reset" : "Complete set \(completed + 1)",
                      systemImage: completed >= planned ? "arrow.counterclockwise" : "checkmark")
                    .contentTransition(.opacity)
            }
            .buttonStyle(.primary)
            .sensoryFeedback(.success, trigger: completed)
            .accessibilityHint("Try logging a sample set")

            HStack(spacing: 8) {
                ForEach(0..<planned, id: \.self) { index in
                    HStack(spacing: 6) {
                        Image(systemName: index < completed ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(index < completed ? Theme.positive : Color.secondary.opacity(0.5))
                            .symbolEffect(.bounce, value: index < completed)
                        Text("82.5 × 10").font(.footnote.monospacedDigit())
                            .foregroundStyle(index < completed ? .primary : .tertiary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            Text("Try it – it's a real button.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.top, 24)
        .accessibilityElement(children: .contain)
    }

    private func valueBox(_ value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.system(size: 34, weight: .semibold, design: .rounded)).monospacedDigit()
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .background(Color(.tertiarySystemFill), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// From barbell to dumbbells – with an honest estimate.
private struct SwitchIllustration: View {
    let isActive: Bool
    @State private var switched = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            exerciseRow(name: "Bench Press", detail: "82.5 × 10 today", symbol: "figure.strengthtraining.traditional", dimmed: switched)
            HStack {
                Image(systemName: "arrow.down")
                    .font(.headline)
                    .foregroundStyle(Theme.accent)
                    .rotationEffect(.degrees(switched ? 0 : -90))
                Text("Bench is taken").font(.subheadline).foregroundStyle(.secondary)
            }
            .padding(.leading, 12)
            VStack(alignment: .leading, spacing: 10) {
                exerciseRow(name: "Dumbbell Bench Press", detail: "No history yet", symbol: "dumbbell.fill", dimmed: false)
                HStack(spacing: 8) {
                    Image(systemName: "wand.and.stars").foregroundStyle(Theme.accent)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Suggested start ≈ 30 kg / hand").font(.subheadline.weight(.semibold))
                        Text("Estimated from Bench Press · tap to change").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .opacity(switched ? 1 : 0)
            .offset(y: switched ? 0 : 16)
        }
        .padding(20)
        .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.top, 24)
        .onAppear(perform: play)
        .onChange(of: isActive) { _, active in if active { play() } }
    }

    private func exerciseRow(name: String, detail: String, symbol: String, dimmed: Bool) -> some View {
        HStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.title3)
                .foregroundStyle(Theme.accent)
                .frame(width: 40, height: 40)
                .background(Theme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .opacity(dimmed ? 0.45 : 1)
    }

    private func play() {
        guard !switched else { return }
        if reduceMotion {
            switched = true
        } else {
            withAnimation(.spring(response: 0.6, dampingFraction: 0.8).delay(0.4)) { switched = true }
        }
    }
}

// MARK: - Preferences

private struct PreferencesPage: View {
    @Binding var preferences: OnboardingPreferences

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("TWO QUICK CHOICES").font(.caption.weight(.semibold)).tracking(0.8).foregroundStyle(Theme.accent)
                    Text("Make it yours.").font(.largeTitle.bold()).tracking(-0.5)
                    Text("You can change both any time in Settings.").foregroundStyle(.secondary)
                }
                .padding(.top, 24)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Weights in").font(.headline)
                    Picker("Weight unit", selection: $preferences.units) {
                        Text("Kilograms").tag(WeightUnit.kg)
                        Text("Pounds").tag(WeightUnit.lb)
                    }
                    .pickerStyle(.segmented)
                }

                VStack(alignment: .leading, spacing: 12) {
                    Text("Current goal").font(.headline)
                    ForEach(GoalPhase.allCases, id: \.self) { phase in
                        GoalOption(phase: phase, isSelected: preferences.goal == phase) {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) { preferences.goal = phase }
                        }
                    }
                }

                Label("Your data stays on this device until you create an account.", systemImage: "lock")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .sensoryFeedback(.selection, trigger: preferences)
    }
}

private struct GoalOption: View {
    let phase: GoalPhase
    let isSelected: Bool
    let action: () -> Void

    private var detail: String {
        switch phase {
        case .bulk: "Build muscle, eat a little more"
        case .cut: "Lose fat, keep your strength"
        case .maintenance: "Get stronger at a steady weight"
        }
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(phase.displayName).font(.body.weight(.semibold))
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Theme.accent : Color.secondary.opacity(0.4))
            }
            .padding(16)
            .frame(minHeight: 60)
            .background(Theme.cardBackground, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(isSelected ? Theme.accent : .clear, lineWidth: 2)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#Preview("Onboarding") {
    OnboardingView { _ in }
}
