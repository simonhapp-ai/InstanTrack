import SwiftUI
import InstanTrackKit

/// After the shutter: the photo, what the AI recognised (editable), then "Weiter" to the review.
/// If nothing is recognised the photo is kept for the check-in and the food is searched or spoken instead.
struct PhotoAnalysisView: View {
    enum Phase: Equatable {
        case analyzing
        case results
        case failed(String)
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let image: UIImage
    let switchMode: (CaptureMode) -> Void
    let done: () -> Void

    @State private var phase: Phase = .analyzing
    /// The result is there: the loading screen plays its ending.
    @State private var isDone = false
    @State private var items: [LoggedFood] = []
    @State private var suggestions: [LoggedFood] = []
    @State private var editing: LoggedFood?
    private let ai = AppleFoodAI()

    var body: some View {
        NavigationStack {
            Group {
                if phase == .analyzing {
                    FoodLoadingView(image: image, isDone: isDone).transition(.opacity)
                } else {
                    results.transition(.opacity)
                }
            }
            .background(Theme.background)
            .navigationTitle("Dein Essen")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Weiter", action: accept).fontWeight(.bold).disabled(items.isEmpty || phase == .analyzing)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if phase == .results {
                    Button("Weiter", action: accept).buttonStyle(.primary).disabled(items.isEmpty).padding(.horizontal, 20).padding(.bottom, 8)
                }
            }
            .sheet(item: $editing) { item in
                AmountSheet(food: item.food, origin: .photo, existing: item) { updated in
                    if let index = items.firstIndex(where: { $0.id == updated.id }) { items[index] = updated }
                }
            }
        }
        .animation(Theme.Motion.standard, value: phase)
        .task { await analyze() }
    }

    private var results: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(maxWidth: .infinity)
                    .frame(height: 280)
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .accessibilityLabel("Dein Foto")
                switch phase {
                case .analyzing:
                    EmptyView()
                case .results:
                    if !items.isEmpty { CardSection("Erkannt") {
                        ForEach(items) { item in
                            Button { editing = item } label: { FoodRow(item: item) }.buttonStyle(.plain)
                                .contextMenu { Button("Entfernen", role: .destructive) { items.removeAll { $0.id == item.id } } }
                        }
                    } }
                    if !suggestions.isEmpty { suggestionCard }
                    if !items.isEmpty {
                        Text("Mengen sind geschätzt – tippe auf eine Zeile, um sie anzupassen. Die App merkt sich deine Korrekturen.").font(.caption).foregroundStyle(.secondary)
                    }
                    if offersServer { consentCard }
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Fehlt etwas?").font(.subheadline.weight(.bold))
                        otherWays
                    }
                case .failed(let reason):
                    Card {
                        Label(reason, systemImage: "sparkles").font(.subheadline.weight(.semibold))
                        Text("Dein Foto bleibt für den Check-in dabei – such das Essen oder sprich es ein.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        otherWays
                    }
                    if offersServer { consentCard }
                }
            }
            .padding(20)
        }
    }

    /// Apple Intelligence where the iPhone has it, then the server (account + consent), otherwise the classifier that
    /// runs on every iPhone. The first two also estimate amounts.
    private func analyze() async {
        let start = ContinuousClock.now
        #if DEBUG
        if UIPreview.name == "photo-parts" { return show(Self.previewSalad) }
        if UIPreview.name == "photo-loading" {
            try? await Task.sleep(for: .seconds(8))
            return await finish(Self.previewSalad, since: start)
        }
        #endif
        if ai.supportsPhotos, let recognized = try? await ai.recognize(photo: image) { return await finish(recognized, since: start) }
        // Started right away, so the fallback is there without another wait.
        async let labels = VisionFoodClassifier.labels(in: image.resized(maxSide: 1024))
        if let recognized = await model.recognizeOnServer(image) { return await finish(recognized, since: start) }
        var guess = PhotoLabelMapper.guess((try? await labels) ?? [])
        #if DEBUG && targetEnvironment(simulator)
        // Apple's classifier does not run in the simulator: fixed labels for the screenshot.
        if UIPreview.name?.hasPrefix("photo") == true {
            guess = PhotoLabelMapper.guess([PhotoLabel("fried_egg", confidence: 0.51, isReliable: true),
                                            PhotoLabel("bread", confidence: 0.4, isReliable: true),
                                            PhotoLabel("tomato", confidence: 0.2, isReliable: false)])
        }
        #endif
        let learner = model.portionLearner
        items = guess.found.map { Self.entry($0, learner) }
        suggestions = guess.suggestions.map { Self.entry($0, learner) }
        // Nothing found is no success: no "Fertig!".
        guard !guess.isEmpty else { return phase = .failed(FoodAIError.nothingFound.localizedDescription) }
        await playEnding(since: start)
        phase = .results
    }

    /// Bar to the end, food on the plate – then the results.
    private func playEnding(since start: ContinuousClock.Instant) async {
        try? await Task.sleep(until: start + FoodLoadingView.minimum)
        isDone = true
        try? await Task.sleep(for: FoodLoadingView.ending)
    }

    private func finish(_ recognized: [RecognizedFood], since start: ContinuousClock.Instant) async {
        await playEnding(since: start)
        show(recognized)
    }

    private func show(_ recognized: [RecognizedFood]) {
        let learner = model.portionLearner
        func entries(sure: Bool) -> [LoggedFood] {
            FoodResolver.resolve(recognized.filter { $0.isSure == sure }, known: model.data.knownFoods, origin: .photo, learner: learner)
        }
        items = entries(sure: true)
        // Only suspected (oil in the pan, an unclear piece): one tap adds it, nothing is logged unseen.
        suggestions = entries(sure: false)
        phase = .results
    }

    /// "Erlauben" on the card: look at this photo again, now on the server. What was there stays if that fails.
    private func allowServer() {
        model.setPhotoAIConsent(true)
        let before = phase
        isDone = false
        phase = .analyzing
        Task {
            let start = ContinuousClock.now
            if let recognized = await model.recognizeOnServer(image) { await finish(recognized, since: start) } else { phase = before }
        }
    }

    private var offersServer: Bool { !ai.supportsPhotos && model.shouldOfferServerPhotos }

    private var consentCard: some View {
        Card {
            Label("Genauer erkennen, mit Menge?", systemImage: "sparkles").font(.headline)
            Text("Dafür geht dein Essensfoto verkleinert und ohne Ort an unseren Server und an Cloudflare, auch in die USA. Dort erkennt eine KI das Essen. Gespeichert wird es nicht. Essensfotos können etwas über deine Gesundheit verraten – darum fragen wir. Ändern kannst du das jederzeit im Profil.")
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Nein danke") { withAnimation(Theme.Motion.standard) { model.setPhotoAIConsent(false) } }
                    .buttonStyle(.chunky(.neutral, size: .large))
                Button("Erlauben", action: allowServer).buttonStyle(.primary)
            }
        }
    }

    /// The classifier sees what it is, not how much: the usual portion, marked as an estimate.
    private static func entry(_ food: FoodItem, _ learner: PortionLearner) -> LoggedFood {
        LoggedFood(food: food, amount: learner.usualAmount(of: food) ?? food.defaultAmount, amountIsEstimate: true, origin: .photo)
    }

    #if DEBUG
    private static let previewSalad = [
        RecognizedFood(name: "Blattsalat", grams: 60, kcalPer100: 15, low: 50, high: 80),
        RecognizedFood(name: "Tomate", grams: 80, kcalPer100: 18, low: 70, high: 100),
        RecognizedFood(name: "Gurke", grams: 50, kcalPer100: 12, low: 40, high: 60),
        RecognizedFood(name: "Feta", grams: 40, kcalPer100: 264, proteinPer100: 14, carbsPer100: 4, fatPer100: 21, low: 25, high: 70),
        RecognizedFood(name: "Olivenöl", grams: 10, kcalPer100: 884, low: 5, high: 20, isSure: false),
    ]
    #endif

    private var suggestionCard: some View {
        CardSection(items.isEmpty ? "Meinst du …?" : "Auch dabei?") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                ForEach(suggestions) { item in
                    Button {
                        withAnimation(Theme.Motion.standard) {
                            items.append(item)
                            suggestions.removeAll { $0.id == item.id }
                        }
                    } label: {
                        HStack(spacing: 8) {
                            Text(item.food.emoji)
                            Text(item.food.name).font(.subheadline.weight(.bold)).lineLimit(1).minimumScaleFactor(0.8)
                            Spacer(minLength: 0)
                            Image(systemName: "plus").font(.caption.weight(.heavy)).foregroundStyle(Theme.accent)
                        }
                        .padding(.horizontal, 12).frame(minHeight: 46)
                    }
                    .buttonStyle(.tile(selected: false))
                    .accessibilityLabel("\(item.food.name) hinzufügen")
                }
            }
        }
    }

    private var otherWays: some View {
        HStack(spacing: 10) {
            Button { keepPhoto(then: .search) } label: { Label("Suchen", systemImage: "magnifyingglass") }
                .buttonStyle(.chunky(.neutral, size: .large))
            Button { keepPhoto(then: .voice) } label: { Label("Sprechen", systemImage: "mic.fill") }
                .buttonStyle(.chunky(.neutral, size: .large))
        }
    }

    /// What was recognised so far stays on the plate.
    private func keepPhoto(then mode: CaptureMode) {
        model.draftPhoto = image
        if !items.isEmpty { model.addToDraft(items) }
        switchMode(mode)
        dismiss()
    }

    private func accept() {
        model.draftPhoto = image
        model.addToDraft(items)
        done()
        dismiss()
    }
}

/// A food line: emoji, name, amount, source, kcal.
struct FoodRow: View {
    let item: LoggedFood
    var showsChevron = true

    var body: some View {
        HStack(spacing: 12) {
            Text(item.food.emoji).font(.title2).frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.background))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.food.name).font(.headline).lineLimit(1)
                HStack(spacing: 6) {
                    Text(item.amountText).font(.caption).foregroundStyle(.secondary)
                    if item.food.source == .aiEstimate { SourceTag(text: "geschätzt", color: Theme.gold) }
                }
            }
            Spacer(minLength: 6)
            Text(item.nutrients.kcal.map { "\($0.kcalText) kcal" } ?? "? kcal")
                .font(.subheadline.weight(.heavy)).monospacedDigit()
            if showsChevron { Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
