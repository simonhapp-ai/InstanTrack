import SwiftUI
import InstanTrackKit

/// Step 1 after the shutter or after speaking: what the AI recognised (editable), then "Weiter" to the plate.
/// If nothing is recognised the photo is kept for the check-in and the food is searched or spoken instead.
struct MealAnalysisView: View {
    enum Phase: Equatable {
        case analyzing
        case results
        /// No AI result: the card above says why (`gap`), the photo or text stays.
        case empty
    }

    @Environment(AppModel.self) private var model
    let input: MealInput
    let switchMode: (CaptureMode) -> Void
    let close: () -> Void
    let next: () -> Void

    @State private var phase: Phase = .analyzing
    /// The result is there: the loading screen plays its ending.
    @State private var isDone = false
    @State private var items: [LoggedFood] = []
    @State private var suggestions: [LoggedFood] = []
    /// Said, but not found anywhere.
    @State private var unmatched: [String] = []
    @State private var editing: LoggedFood?
    /// Already on the plate (went on and came back): "Weiter" replaces them instead of adding them twice.
    @State private var placed: Set<UUID> = []
    /// What was said – can be corrected and evaluated again.
    @State private var text: String
    @State private var isEditingText = false
    @FocusState private var textFocused: Bool
    /// Why the AI did not look at it. Never replaced by a weaker guess.
    @State private var gap: ServerPhotoGap?
    @State private var showSignIn = false
    /// Typing under "Fehlt etwas?".
    @State private var isSearching = false

    init(input: MealInput, switchMode: @escaping (CaptureMode) -> Void, close: @escaping () -> Void, next: @escaping () -> Void) {
        self.input = input
        self.switchMode = switchMode
        self.close = close
        self.next = next
        if case .text(let text) = input { _text = State(initialValue: text) } else { _text = State(initialValue: "") }
    }

    private var image: UIImage? { if case .photo(let image) = input { image } else { nil } }
    /// The photo, or the text as it stands now.
    private var current: MealInput { image.map(MealInput.photo) ?? .text(text) }

    var body: some View {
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
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Abbrechen", action: cancel) } }
        .safeAreaInset(edge: .bottom) {
            if phase == .results, !isEditingText, !isSearching {
                Button(action: accept) { Label("Weiter zum Teller", systemImage: "arrow.right").labelStyle(TrailingIconLabelStyle()) }
                    .buttonStyle(.primary).disabled(items.isEmpty)
                    .padding(.horizontal, 20).padding(.vertical, 8)
                    .background(Theme.background)
            }
        }
        .sheet(isPresented: $showSignIn, onDismiss: afterSignIn) { SignInSheet() }
        .sheet(item: $editing) { item in
            AmountSheet(food: item.food, origin: item.origin, existing: item) { updated in
                // Created under "Fehlt etwas?": it comes onto the list once its values are saved.
                if let index = items.firstIndex(where: { $0.id == updated.id }) { items[index] = updated } else { addByHand(updated) }
            }
        }
        .animation(Theme.Motion.standard, value: phase)
        .task { if phase == .analyzing { await analyze() } }
        // Back from the plate: amounts changed or removed there count here too.
        .onAppear { if !placed.isEmpty { items = model.draft.filter { placed.contains($0.id) } } }
    }

    private var results: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(maxWidth: .infinity)
                        .frame(height: gap == nil ? 170 : 150)
                        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                        .accessibilityLabel("Dein Foto")
                } else {
                    spokenCard
                }
                // Above the result: further down it hid behind "Weiter" and nobody saw it.
                gapCard
                switch phase {
                case .analyzing:
                    EmptyView()
                case .results:
                    if !items.isEmpty { CardSection(items.contains { $0.origin != .search } ? "Erkannt" : "Auf dem Teller") {
                        EditableFoodList(items: items, edit: { editing = $0 }) { item in items.removeAll { $0.id == item.id } }
                    } }
                    if !unmatched.isEmpty {
                        Card {
                            Label("Nicht gefunden", systemImage: "questionmark.circle.fill").font(.headline)
                            Text(unmatched.map { "„\($0)“" }.formatted(.list(type: .and))).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                    addCard("Fehlt etwas?")
                    if !suggestions.isEmpty { suggestionCard }
                    otherWays
                    if !items.isEmpty {
                        Text("Stimmt etwas nicht? Tippe drauf und ändere Lebensmittel, Menge oder Werte. Die App merkt sich deine Korrekturen.").font(.caption).foregroundStyle(.secondary)
                    }
                case .empty:
                    addCard("Oder selbst eintragen")
                    otherWays
                    if image != nil { Text("Dein Foto bleibt für den Check-in dabei.").font(.caption).foregroundStyle(.secondary) }
                }
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .foodAddScroll(isSearching, proxy)
        }
    }

    private func addCard(_ title: String) -> some View {
        FoodAddCard(title: title, present: items, isSearching: $isSearching, add: addByHand) { editing = $0 }
    }

    private func addByHand(_ item: LoggedFood) {
        items.append(item)
        phase = .results
    }

    /// What you added yourself stays when the photo or text is looked at again.
    private var addedByHand: [LoggedFood] { items.filter { $0.origin == .search } }

    /// Everything that was understood, word for word – misheard words are corrected here.
    private var spokenCard: some View {
        CardSection("Das hast du gesagt") {
            if isEditingText {
                TextField("Dein Essen", text: $text, axis: .vertical).focused($textFocused).font(.body)
                Button("Neu auswerten") {
                    isEditingText = false
                    lookAgain()
                }
                .buttonStyle(.primary)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else {
                Text(text).font(.body).fixedSize(horizontal: false, vertical: true)
                Button { isEditingText = true; textFocused = true } label: { Label("Text ändern", systemImage: "pencil") }
                    .buttonStyle(.secondary)
            }
        }
    }

    private func analyze() async {
        if let image { await analyze(photo: image) } else { await analyzeText() }
    }

    /// The AI on the server reads the whole text. Without it only plain counting is left (`FoodTextParser`, fixed rules, no AI):
    /// good for "200 g Reis und ein Apfel", and the card above the result says so.
    private func analyzeText() async {
        let start = ContinuousClock.now
        #if DEBUG
        if UIPreview.name == "text-result" { return await finish(Self.previewSpokenFoods, since: start) }
        #endif
        switch await model.scanOnServer(current) {
        case .success(let recognized): return await finish(recognized, since: start)
        case .failure(let reason): gap = reason
        }
        let parsed = FoodTextParser.parse(text, library: model.data.knownFoods.filter { $0.source == .custom } + FoodLibrary.foods + model.data.knownFoods)
        unmatched = parsed.filter { $0.food == nil }.map(\.query)
        items = FoodResolver.resolve(parsed, origin: .voice) + addedByHand
        suggestions = []
        phase = items.isEmpty ? .empty : .results
    }

    private func analyze(photo image: UIImage) async {
        let start = ContinuousClock.now
        #if DEBUG
        if ["photo-parts", "photo-add"].contains(UIPreview.name) { return show(Self.previewSalad) }
        if UIPreview.name == "photo-loading" {
            try? await Task.sleep(for: .seconds(8))
            return await finish(Self.previewSalad, since: start)
        }
        if UIPreview.name == "photo-failed" { return (gap, phase) = (.failed, .empty) }
        #endif
        switch await model.scanOnServer(current) {
        case .success(let recognized): await finish(recognized, since: start)
        case .failure(let reason): fail(reason)
        }
    }

    private func fail(_ reason: ServerPhotoGap) {
        (gap, phase) = (reason, items.isEmpty ? .empty : .results)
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
            FoodResolver.resolve(recognized.filter { $0.isSure == sure }, known: model.data.knownFoods, origin: input.isPhoto ? .photo : .voice, learner: learner)
        }
        items = entries(sure: true) + addedByHand
        // Only suspected (oil in the pan, an unclear piece): one tap adds it, nothing is logged unseen.
        suggestions = entries(sure: false)
        unmatched = []
        gap = nil
        phase = .results
    }

    /// "Erlauben" on the card: look at it again, now on the server. What was there stays if that fails.
    private func allowServer() {
        model.answerAIConsent(true, for: input)
        lookAgain()
    }

    /// Signed in from the card: the AI question was asked there, so with a yes it looks again at once.
    private func afterSignIn() {
        guard gap == .noAccount, model.serverPhotosAvailable else { return }
        if model.needsAIAnswer { gap = .notAsked }
        else if input.isPhoto ? model.usesServerPhotos : model.usesServerTexts { lookAgain() }
        else { gap = .declined }
    }

    private func lookAgain() {
        isDone = false
        phase = .analyzing
        Task {
            // A changed text is evaluated from the start.
            guard input.isPhoto else { return await analyzeText() }
            let start = ContinuousClock.now
            switch await model.scanOnServer(current) {
            case .success(let recognized): await finish(recognized, since: start)
            case .failure(let reason): fail(reason)
            }
        }
    }

    /// Why there is no AI result, and the one step that changes it.
    @ViewBuilder
    private var gapCard: some View {
        switch gap {
        case nil: EmptyView()
        case .notAsked: consentCard
        case .noAccount:
            reasonCard("Melde dich für die KI an", "person.crop.circle.badge.plus",
                       input.isPhoto ? "Eine KI auf unserem Server erkennt dein Essen und schätzt die Mengen. Dafür brauchst du nur dein kostenloses Instan-Konto."
                                     : "Eine KI auf unserem Server liest den ganzen Text und schätzt die Mengen. Dafür brauchst du nur dein kostenloses Instan-Konto.") {
                Button("Anmelden") { showSignIn = true }.buttonStyle(.primary)
            }
        case .failed:
            reasonCard("Die KI ist gerade nicht erreichbar", "wifi.exclamationmark", "Prüf deine Internetverbindung und versuch es nochmal.") {
                Button("Nochmal versuchen", action: lookAgain).buttonStyle(.primary)
            }
        case .dailyLimit: reasonCard("Für heute aufgebraucht", "moon.zzz.fill", "Die KI hat ein Tageslimit. Morgen geht sie wieder.") { EmptyView() }
        case .declined:
            reasonCard("Die KI-Erkennung ist aus", "sparkles", "Du hast sie ausgeschaltet. Ohne sie erkennt die App \(input.isPhoto ? "keine Fotos" : "nur einfache Sätze").") {
                Button("Einschalten") { withAnimation(Theme.Motion.standard) { gap = .notAsked } }.buttonStyle(.secondary)
            }
        case .nothingFound:
            reasonCard("Kein Essen erkannt", "questionmark.circle.fill", input.isPhoto ? "Versuch es mit mehr Licht und näher dran." : "In dem Text kommt für die KI kein Essen vor.") { EmptyView() }
        }
    }

    private func reasonCard(_ title: String, _ symbol: String, _ text: String, @ViewBuilder action: () -> some View) -> some View {
        Card {
            Label(title, systemImage: symbol).font(.headline)
            Text(text).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            action()
            if items.contains(where: { $0.origin != .search }) {
                Text("Unten steht, was die App ohne KI verstanden hat. Nicht genannte Mengen sind übliche Portionen.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var consentCard: some View {
        Card {
            Label("Darf die KI dein Essen erkennen?", systemImage: "sparkles").font(.headline)
            Text("Dafür gehen deine Essensfotos (verkleinert, ohne Ort) und der Text, den du einsprichst oder tippst, an unseren Server und an Cloudflare, auch in die USA. Dort erkennt eine KI das Essen. Deine Aufnahme schicken wir nicht mit, und gespeichert wird auf dem Server nichts. Weil Essen etwas über deine Gesundheit verraten kann, fragen wir. Ändern kannst du das jederzeit im Profil.")
                .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button("Nein danke") { withAnimation(Theme.Motion.standard) { model.answerAIConsent(false, for: input); gap = .declined } }
                    .buttonStyle(.chunky(.neutral, size: .large))
                Button("Erlauben", action: allowServer).buttonStyle(.primary)
            }
        }
    }

    #if DEBUG
    private static let previewSalad = [
        RecognizedFood(name: "Blattsalat", grams: 60, kcalPer100: 15, low: 50, high: 80),
        RecognizedFood(name: "Tomate", grams: 80, kcalPer100: 18, low: 70, high: 100),
        RecognizedFood(name: "Gurke", grams: 50, kcalPer100: 12, low: 40, high: 60),
        RecognizedFood(name: "Feta", grams: 40, kcalPer100: 264, proteinPer100: 14, carbsPer100: 4, fatPer100: 21, low: 25, high: 70),
        RecognizedFood(name: "Olivenöl", grams: 10, kcalPer100: 884, low: 5, high: 20, isSure: false),
    ]
    private static let previewSpokenFoods = [
        RecognizedFood(name: "Vollkornbrot", grams: 100, kcalPer100: 215, low: 80, high: 120),
        RecognizedFood(name: "Frischkäse", grams: 40, kcalPer100: 250, low: 30, high: 60),
        RecognizedFood(name: "Ei", grams: 60, kcalPer100: 150, low: 55, high: 65),
        RecognizedFood(name: "Cappuccino", grams: 300, kcalPer100: 40, low: 250, high: 350),
        RecognizedFood(name: "Hähnchen", grams: 150, kcalPer100: 165, low: 120, high: 200),
        RecognizedFood(name: "Reis", grams: 300, kcalPer100: 130, low: 300, high: 300),
        RecognizedFood(name: "Brokkoli", grams: 120, kcalPer100: 34, low: 80, high: 180),
        RecognizedFood(name: "Olivenöl", grams: 10, kcalPer100: 884, low: 5, high: 15, isSure: false),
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
                            FoodIcon(item.food, size: 17)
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
            Button { keep(then: .voice) } label: { Label(input.isPhoto ? "Sprechen" : "Mehr sagen", systemImage: "mic.fill") }
                .buttonStyle(.chunky(.neutral, size: .large))
            Button { keep(then: .barcode) } label: { Label("Barcode", systemImage: "barcode.viewfinder") }
                .buttonStyle(.chunky(.neutral, size: .large))
        }
    }

    /// What was recognised so far stays on the plate.
    private func keep(then mode: CaptureMode) {
        putOnPlate()
        switchMode(mode)
        close()
    }

    private func accept() {
        putOnPlate()
        next()
    }

    private func putOnPlate() {
        placed.forEach(model.removeFromDraft)
        if let image { model.draftPhoto = image }
        if !items.isEmpty { model.addToDraft(items) }
        placed = Set(items.map(\.id))
    }

    private func cancel() {
        placed.forEach(model.removeFromDraft)
        if !placed.isEmpty, image != nil { model.draftPhoto = nil }
        close()
    }
}

/// Foods with everything visible: tap the row = change the amount, bin = remove. Nothing hides behind a swipe.
struct EditableFoodList: View {
    let items: [LoggedFood]
    let edit: (LoggedFood) -> Void
    /// nil = the last food of a meal: then the whole meal is deleted instead.
    let remove: ((LoggedFood) -> Void)?

    var body: some View {
        ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
            HStack(spacing: 4) {
                Button { edit(item) } label: { FoodRow(item: item, showsChevron: false) }.buttonStyle(.plain)
                    .accessibilityHint("Lebensmittel, Menge oder Werte ändern")
                if let remove { Button { withAnimation(Theme.Motion.standard) { remove(item) } } label: {
                    Image(systemName: "trash").font(.subheadline.weight(.bold)).foregroundStyle(Theme.negative).frame(width: 40, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(item.food.name) entfernen") }
            }
            if index < items.count - 1 { Rectangle().fill(Theme.border).frame(height: 1.5) }
        }
    }
}

/// "Weiter →": the arrow points to where it goes.
struct TrailingIconLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 8) { configuration.title; configuration.icon }
    }
}

/// A food line: emoji, name, amount, source, kcal.
struct FoodRow: View {
    let item: LoggedFood
    var showsChevron = true

    var body: some View {
        HStack(spacing: 12) {
            FoodIcon(item.food, size: 22).frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12).fill(Theme.background))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.food.name).font(.headline).lineLimit(2)
                // Side by side where it fits, otherwise below each other – never broken inside a word.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 6) { details }
                    VStack(alignment: .leading, spacing: 3) { details }
                }
            }
            Spacer(minLength: 6)
            Text(item.nutrients.kcal.map { "\($0.kcalText) kcal" } ?? "? kcal")
                .font(.subheadline.weight(.heavy)).monospacedDigit().lineLimit(1).fixedSize()
            if showsChevron { Image(systemName: "chevron.right").font(.caption.weight(.bold)).foregroundStyle(.tertiary) }
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var details: some View {
        Text(item.amountText).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        if item.food.source == .aiEstimate { SourceTag(text: "geschätzt", color: Theme.gold) }
        if item.food.source == .custom { SourceTag(text: "eigene Angabe", color: Theme.teal) }
    }
}
