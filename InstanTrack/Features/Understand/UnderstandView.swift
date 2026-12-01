import SwiftUI
import InstanTrackKit

/// "Verstehen & Bodymap": interactive body, muscle focus, search with AI answer, articles.
struct UnderstandView: View {
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout
    @State private var preset: BodyMapPreset = .frontUpper
    @State private var selected: MuscleGroup?
    @State private var question = ""
    @State private var askedQuestion: AskedQuestion?
    @State private var spin = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    struct AskedQuestion: Identifiable {
        let id = UUID()
        let text: String
    }

    var body: some View {
        let _ = session.store.revision
        let stats = WeekStats.compute(repository: session.workoutRepository, catalog: workout.catalog)
        let maxSets = max(10, stats.setsByMuscle.values.max() ?? 0)
        let heat = stats.setsByMuscle.mapValues { $0 / maxSets }

        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Picker("Ansicht", selection: $preset) {
                        ForEach(BodyMapPreset.allCases) { Text($0.title).tag($0) }
                    }
                    .pickerStyle(.segmented)

                    VStack(spacing: 0) {
                        ZStack(alignment: .topTrailing) {
                            BodyMapView(preset: preset, selected: selected, heat: heat, reduceMotion: reduceMotion,
                                        spinTrigger: spin) { group in
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { selected = group }
                            }
                            .frame(height: 380)
                            if !reduceMotion {
                                Button { spin += 1 } label: {
                                    Image(systemName: "rotate.3d").font(.subheadline.weight(.heavy)).foregroundStyle(Theme.accent)
                                        .frame(width: 41, height: 41)
                                }
                                .buttonStyle(.tile(corner: 14))
                                .padding(10)
                                .accessibilityLabel("Körper einmal drehen")
                            }
                        }
                        // Compact strip under the model – never covers it.
                        if let selected {
                            SelectedMuscleStrip(muscle: selected, stats: stats) {
                                withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) { self.selected = nil }
                            }
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                        } else {
                            HeatLegend().padding(.horizontal, 12).padding(.bottom, 10)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Theme.corner, style: .continuous))
                    .cardSurface()
                    .sensoryFeedback(.selection, trigger: selected)

                    // Accessible alternative to tapping the 3D model.
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(MuscleGroup.allCases) { group in
                                ChoiceChip(title: group.displayName, isSelected: selected == group) {
                                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                        selected = selected == group ? nil : group
                                        preset = Self.preset(for: group)
                                    }
                                }
                            }
                        }
                    }

                    if let selected {
                        MuscleFocusCard(muscle: selected, stats: stats)
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    } else {
                        Text("Tippe auf einen Muskel, um wichtige Übungen und deine Werte zu sehen.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }

                    HStack {
                        Image(systemName: "magnifyingglass").foregroundStyle(.secondary).fontWeight(.bold)
                        TextField("Frag etwas, z. B. Wie wachsen Muskeln?", text: $question)
                            .submitLabel(.search)
                            .onSubmit(ask)
                        if !question.isEmpty {
                            Button("Fragen", action: ask).font(.subheadline.weight(.semibold))
                        }
                    }
                    .padding(12)
                    .cardSurface(corner: 14)

                    Text("Beiträge").font(.title3.weight(.semibold))
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 12) {
                            ForEach(articles) { article in
                                NavigationLink(value: article) { ArticleCard(article: article) }.buttonStyle(.plain)
                            }
                        }
                    }
                }
                .padding()
            }
            .background(Theme.background)
            .navigationTitle("Verstehen")
            .navigationDestination(for: Article.self) { ArticleView(article: $0) }
            .navigationDestination(for: ExerciseDefinition.self) { ExerciseHistoryView(exercise: $0) }
            .sheet(item: $askedQuestion) { asked in AskView(question: asked.text).environment(session) }
            .task { await session.articles.refreshIfNeeded() }
        }
    }

    private var articles: [Article] {
        guard let selected else { return session.articles.articles }
        let matching = session.articles.articles(for: selected)
        return matching + session.articles.articles.filter { !matching.contains($0) }
    }

    private func ask() {
        let text = question.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count >= 3 else { return }
        askedQuestion = AskedQuestion(text: text)
    }

    static func preset(for muscle: MuscleGroup) -> BodyMapPreset {
        switch muscle {
        case .back, .triceps: .backUpper
        case .quads, .hamstrings, .glutes, .calves: .legs
        default: .frontUpper
        }
    }
}

/// "Fokus": key exercises with personal estimates and my numbers for the muscle.
struct MuscleFocusCard: View {
    let muscle: MuscleGroup
    let stats: WeekStats
    @Environment(SessionServices.self) private var session
    @Environment(WorkoutService.self) private var workout

    var body: some View {
        let display = session.weightDisplay
        let region = Self.region(for: muscle)
        let index = workout.strengthProfile.regionIndex(region)
        let keyExercises = RecommendationEngine.rankExercises(for: .muscle(muscle), library: workout.catalog.all,
                                                             usage: workout.usage, diversify: false).prefix(3)
        Card {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    SectionLabel("Fokus")
                    Text(muscle.displayName).font(.title2.weight(.bold))
                }
                Spacer()
                Image(systemName: muscle.symbolName).font(.title).foregroundStyle(Theme.accent)
            }
            HStack {
                StatTile(value: "\(stats.sets(for: muscle))", label: "Sätze (7 Tage)")
                StatTile(value: stats.lastTrained[muscle].map { DateText.relativeDay($0) } ?? "–", label: "Zuletzt")
                StatTile(value: StrengthLevel(index: index).displayName, label: "Niveau \(region.displayName)")
            }
            Divider()
            Text("Key-Übungen").font(.subheadline.weight(.semibold))
            ForEach(Array(keyExercises)) { exercise in
                NavigationLink(value: exercise) {
                    HStack {
                        Text(exercise.title).font(.subheadline)
                        Spacer()
                        Text(StartText.text(workout.suggestedStart(for: exercise), exercise: exercise, display: display))
                            .font(.subheadline.weight(.semibold)).monospacedDigit().foregroundStyle(Theme.accent)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            Text("Startwerte aus deinem Training oder deinem Kraftprofil – immer eine Schätzung.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    static func region(for muscle: MuscleGroup) -> StrengthRegion {
        switch muscle {
        case .chest, .shoulders, .triceps: .push
        case .back, .biceps: .pull
        case .quads, .hamstrings, .glutes, .calves: .legs
        case .core: .core
        }
    }
}

/// Compact strip for the selected muscle under the 3D model.
struct SelectedMuscleStrip: View {
    let muscle: MuscleGroup
    let stats: WeekStats
    let onClose: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: muscle.symbolName).font(.title3.weight(.bold)).foregroundStyle(.white)
                .frame(width: 40, height: 40).chunky(.primary, corner: 12, lip: 3)
            VStack(alignment: .leading, spacing: 1) {
                Text(muscle.displayName).font(.headline)
                Text("\(stats.sets(for: muscle)) Sätze in 7 Tagen · zuletzt \(stats.lastTrained[muscle].map { DateText.relativeDay($0) } ?? "–")")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark").font(.caption.weight(.bold)).frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Auswahl aufheben")
        }
        .padding(.horizontal, 12).padding(.vertical, 6)
        .background(Theme.accentSoft)
        .accessibilityElement(children: .combine)
    }
}

/// Grey → orange → red: sets this week.
struct HeatLegend: View {
    var body: some View {
        HStack(spacing: 8) {
            Text("0").font(.caption2).foregroundStyle(.secondary)
            Capsule()
                .fill(LinearGradient(colors: [Color(red: 0.66, green: 0.68, blue: 0.74), Theme.accent, Color(red: 0.9, green: 0.22, blue: 0.1)],
                                     startPoint: .leading, endPoint: .trailing))
                .frame(width: 90, height: 6)
            Text("viele Sätze diese Woche").font(.caption2).foregroundStyle(.secondary)
            Spacer()
            Label("Wischen zum Drehen", systemImage: "hand.draw").font(.caption2).foregroundStyle(.tertiary)
        }
        .accessibilityElement(children: .combine)
    }
}

struct ArticleCard: View {
    let article: Article

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ArticleHeaderArt(category: article.category, height: 84)
            Text(article.title).font(.headline).lineLimit(2).multilineTextAlignment(.leading)
            Text(article.takeaway ?? article.summary).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Text("\(article.readingMinutes) min Lesezeit").font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(10)
        .frame(width: 230, height: 250, alignment: .topLeading)
        .cardSurface()
        .accessibilityElement(children: .combine)
    }
}

struct ArticleView: View {
    let article: Article

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ArticleHeaderArt(category: article.category, height: 170)
                Text(article.title).font(.largeTitle.bold()).tracking(-0.5)
                Text("\(article.readingMinutes) min Lesezeit").font(.caption).foregroundStyle(.tertiary)
                MarkdownBody(blocks: article.blocks)
            }
            .padding()
        }
        .background(Theme.background)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Renders the article blocks: takeaway box, headings, lists, **bold** inline and diagrams.
struct MarkdownBody: View {
    let blocks: [ArticleBlock]

    init(blocks: [ArticleBlock]) { self.blocks = blocks }
    init(text: String) { self.blocks = ArticleBlock.parse(text) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                switch block {
                case .takeaway(let text):
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "lightbulb.fill").foregroundStyle(Theme.accent)
                        Text(inline(text)).font(.headline)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.accentSoft, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.accent, lineWidth: 2))
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("Kurz gesagt: \(text)")
                case .heading(let text):
                    Text(inline(text)).font(.title3.weight(.semibold)).padding(.top, 6)
                case .paragraph(let text):
                    Text(inline(text))
                case .bullet(let text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("•").foregroundStyle(Theme.accent)
                        Text(inline(text))
                    }
                case .numbered(let number, let text):
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text("\(number).").foregroundStyle(Theme.accent).monospacedDigit()
                        Text(inline(text))
                    }
                case .visual(let visual):
                    ArticleVisualView(visual: visual).padding(.vertical, 4)
                }
            }
        }
        .font(.body)
    }

    private func inline(_ text: String) -> AttributedString {
        (try? AttributedString(markdown: text)) ?? AttributedString(text)
    }
}

/// Search popup: matching articles + a short AI answer (if available).
struct AskView: View {
    let question: String
    @Environment(SessionServices.self) private var session
    @Environment(\.dismiss) private var dismiss
    @State private var answer: ExplainAnswer?
    @State private var message: String?
    @State private var isLoading = false

    var body: some View {
        let matches = session.articles.search(question)
        NavigationStack {
            List {
                Section {
                    Text(question).font(.headline)
                }
                Section {
                    if isLoading {
                        HStack { ProgressView(); Text("Denkt nach …").foregroundStyle(.secondary) }
                    } else if let answer {
                        Text(answer.answer)
                        ForEach(answer.related, id: \.self) { title in
                            if let article = session.articles.articles.first(where: { $0.title == title }) {
                                NavigationLink(value: article) { Label(article.title, systemImage: "book") }
                            }
                        }
                    } else if let message {
                        Text(message).foregroundStyle(.secondary)
                    }
                } header: {
                    Label("KI-Antwort", systemImage: "sparkles")
                } footer: {
                    Text("Kurze Erklärung von Gemini – keine medizinische Beratung.")
                }
                Section("Passende Beiträge") {
                    if matches.isEmpty { Text("Kein passender Beitrag gefunden.").foregroundStyle(.secondary) }
                    ForEach(matches) { article in
                        NavigationLink(value: article) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(article.title)
                                Text(article.summary).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Vorschläge")
            .navigationBarTitleDisplayMode(.inline)
            .navigationDestination(for: Article.self) { ArticleView(article: $0) }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Fertig") { dismiss() } } }
            .task { await load() }
        }
    }

    private func load() async {
        guard session.gemini.isAvailable else {
            message = "Die KI-Antwort gibt es mit einem Konto. Die passenden Beiträge findest du unten."
            return
        }
        isLoading = true
        defer { isLoading = false }
        do {
            answer = try await session.gemini.explain(question, articleTitles: session.articles.articles.map(\.title))
        } catch {
            message = (error as? LocalizedError)?.errorDescription ?? "Die KI ist gerade nicht verfügbar."
        }
    }
}
