import PhotosUI
import SwiftUI
import InstanTrackKit

/// What opens the amount sheet.
struct AmountRequest: Identifiable {
    let id = UUID()
    var food: FoodItem
    var origin: CaptureOrigin
    var amount: Double?
}

/// Home: the big camera with the lens row. Foto · Barcode · Sprechen · Suchen → `MealFlowView`.
struct CaptureView: View {
    @Environment(AppModel.self) private var model
    private let camera = CameraController.shared
    @State private var speech = SpeechTranscriber()
    @State private var mode: CaptureMode = {
        switch UIPreview.name {
        case "capture-barcode": .barcode
        case "capture-voice", "capture-recording", "voice-file": .voice
        case "capture-search": .search
        default: .photo
        }
    }()
    @State private var flow: MealFlowView.Start? = UIPreview.name?.hasPrefix("review") == true ? .plate : nil
    @State private var spoken = ""
    @State private var voiceHint: String?
    /// The finger is on the microphone.
    @State private var isHolding = false
    @State private var isTakingPhoto = false
    @FocusState private var typing: Bool
    @State private var searched = UIPreview.name == "capture-search" ? "Joghurt" : ""
    @State private var amountRequest: AmountRequest?
    @State private var plateAfterSheet = false
    @State private var showPicker = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var lookupMessage: String?
    @State private var manualBarcode = ""
    @State private var showBarcodeEntry = false
    private let lookup: ProductLookup = OpenFoodFactsClient()

    var body: some View {
        ZStack {
            cameraLayer
            if mode == .barcode { if cameraIsOpen { barcodeLayer } else if let lookupMessage { message(lookupMessage).offset(y: 120) } }
            VStack(spacing: 12) {
                panel
                if !typing { bottomBar }
            }
        }
        .background(Theme.cameraBackground)
        .onAppear {
            updateMode()
            #if DEBUG
            preview()
            #endif
        }
        .onChange(of: mode) { _, _ in updateMode() }
        .onChange(of: model.tab) { _, _ in updateMode() }
        // The camera key of a chat opens the camera, whatever was used last.
        .onChange(of: model.checkInFor) { _, chat in if chat != nil { mode = .photo } }
        .onChange(of: camera.lastBarcode) { _, code in if let code { Task { await lookUp(barcode: code) } } }
        .onDisappear { speech.stop() }
        .photosPicker(isPresented: $showPicker, selection: $pickedItem, matching: .images)
        .onChange(of: pickedItem) { _, item in Task { await load(item) } }
        .fullScreenCover(item: $flow) { start in
            MealFlowView(start: start) { mode = $0 }
        }
        .sheet(item: $amountRequest, onDismiss: openPlateIfNeeded) { request in
            AmountSheet(food: request.food, origin: request.origin, amount: request.amount) { item in
                model.addToDraft([item])
                plateAfterSheet = true
                searched = ""
            }
        }
        // Sent: what was said is in the diary now.
        .onChange(of: model.toast) { _, toast in if toast != nil, !model.toastIsWarning { spoken = "" } }
        .alert("Barcode eingeben", isPresented: $showBarcodeEntry) {
            TextField("EAN, z. B. 4006381333931", text: $manualBarcode).keyboardType(.numberPad)
            Button("Suchen") { let code = manualBarcode; manualBarcode = ""; Task { await lookUp(barcode: code) } }
            Button("Abbrechen", role: .cancel) {}
        }
    }

    // MARK: Layers

    @ViewBuilder
    private var cameraLayer: some View {
        switch camera.status {
        case .idle, .running:
            // Stays in place in every mode; speaking and searching only cover it.
            CameraPreview(camera: camera)
                .overlay { if mode == .voice || mode == .search { Theme.cameraBackground } }
                .ignoresSafeArea()
        case .notAsked, .denied, .unavailable:
            CameraPlaceholder(status: camera.status, mode: mode, allow: { Task { await camera.start(asking: true) } }) { showPicker = true }
        }
    }

    private var barcodeLayer: some View {
        VStack(spacing: 16) {
            BarcodeFrame()
            message(lookupMessage ?? mode.hint)
        }
    }

    private var cameraIsOpen: Bool { camera.status == .running || camera.status == .idle }

    private func message(_ text: String) -> some View {
        Text(text)
            .font(.subheadline.weight(.bold)).foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(Capsule().fill(.black.opacity(0.45)))
    }

    /// Above the shutter: the camera's keys, or the panel for speaking and searching.
    @ViewBuilder
    private var panel: some View {
        switch mode {
        case .photo, .barcode:
            cameraKeys
            Spacer()
        case .voice:
            VoicePanel(speech: speech, lastText: spoken, hint: voiceHint, typing: $typing, submit: analyze)
                .padding(.top, 8)
        case .search:
            SearchPanel(lookup: lookup, query: $searched, focused: $typing) { food, amount in
                // Before the sheet: iOS brings the keyboard back for a field that was active when the sheet opened.
                typing = false
                amountRequest = AmountRequest(food: food, origin: .search, amount: amount)
            }
                .padding(.top, 8)
        }
    }

    private var cameraKeys: some View {
        HStack(alignment: .top) {
            Spacer()
            VStack(spacing: 10) {
                Button { camera.flashOn.toggle() } label: {
                    Image(systemName: camera.flashOn ? "bolt.fill" : "bolt.slash.fill")
                        .font(.system(size: 19, weight: .bold)).frame(width: 46, height: 46)
                        .foregroundStyle(camera.flashOn ? Theme.gold : .white)
                        .chunky(.glass, corner: 16)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(camera.flashOn ? "Blitz aus" : "Blitz an")

                if mode == .photo {
                    Button { showPicker = true } label: {
                        Image(systemName: "photo.on.rectangle").font(.system(size: 18, weight: .bold)).frame(width: 46, height: 46)
                            .chunky(.glass, corner: 16)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Foto aus Mediathek")
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private var bottomBar: some View {
        VStack(spacing: 14) {
            if let slot = model.chosenSlot, let day = model.chosenDay, !speech.isListening {
                Button { withAnimation(Theme.Motion.standard) { model.forgetChosenMeal() } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: slot.symbol)
                        Text("\(slot.title) \(model.forDay(day))")
                        Image(systemName: "xmark").font(.caption.weight(.heavy)).opacity(0.7)
                    }
                    .font(.subheadline.weight(.heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 14).frame(minHeight: 40)
                    .chunky(.glass, corner: 14)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(slot.title) \(model.forDay(day))")
                .accessibilityHint("Tippen hebt die Auswahl auf")
            }
            if !model.draft.isEmpty, !speech.isListening {
                Button { flow = .plate } label: {
                    HStack(spacing: 8) {
                        HStack(spacing: 2) { ForEach(model.draft.prefix(4)) { FoodIcon($0.food, size: 16) } }
                        Text("\(model.draft.count) auf dem Teller · \(model.draftNutrients.kcal?.kcalText ?? "–") kcal")
                        Image(systemName: "chevron.right")
                    }
                    .font(.subheadline.weight(.heavy))
                    .padding(.horizontal, 16).frame(minHeight: 40)
                }
                .buttonStyle(.chunky(.primary))
                .transition(.scale.combined(with: .opacity))
            }
            ModeCarousel(mode: $mode, speech: speech, shutter: shutter, hold: startSpeaking, release: stopSpeaking)
        }
        .padding(.bottom, 8)
        .animation(Theme.Motion.standard, value: model.draft.count)
    }

    // MARK: Actions

    private func shutter() {
        switch mode {
        case .photo:
            switch camera.status {
            case .running: takePhoto()
            case .idle, .notAsked: Task { await camera.start(asking: true) }
            case .denied, .unavailable: showPicker = true
            }
        case .barcode:
            showBarcodeEntry = true
        case .voice:
            // VoiceOver and switch control cannot hold: there one tap starts and the next one ends the recording.
            if UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning {
                if speech.isListening { stopSpeaking() } else { startSpeaking() }
            } else {
                voiceHint = "Nicht nur tippen: gedrückt halten, solange du sprichst"
            }
        case .search:
            break
        }
    }

    private func takePhoto() {
        guard !isTakingPhoto else { return }
        isTakingPhoto = true
        Task {
            defer { isTakingPhoto = false }
            if let image = await camera.capturePhoto() { flow = .analyze(.photo(image)) }
        }
    }

    private func startSpeaking() {
        guard !speech.isListening, !speech.isBusy else { return }
        isHolding = true
        typing = false
        voiceHint = nil
        spoken = ""
        speech.reset()
        Task { await speech.start() }
    }

    private func stopSpeaking() {
        guard isHolding else { return }
        isHolding = false
        // The first hold only asked for the permissions.
        guard speech.isListening else { return speech.stop() }
        Task {
            let text = await speech.finish().trimmingCharacters(in: .whitespacesAndNewlines)
            // Left the screen meanwhile.
            guard mode == .voice, model.tab == .capture else { return }
            if text.isEmpty {
                voiceHint = "Ich habe nichts gehört. Versuch es nochmal und sprich, solange du hältst."
            } else {
                analyze(text)
            }
        }
    }

    private func analyze(_ text: String) {
        spoken = text.trimmingCharacters(in: .whitespacesAndNewlines)
        speech.reset()
        flow = .analyze(.text(spoken))
    }

    /// The camera itself keeps running (see `CameraController`); only what it reacts to changes.
    private func updateMode() {
        camera.scansBarcodes = mode == .barcode && model.tab == .capture
        typing = false
        voiceHint = nil
        if mode != .voice || model.tab != .capture { speech.stop(); isHolding = false }
    }

    private func load(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
        pickedItem = nil
        flow = .analyze(.photo(image))
    }

    private func lookUp(barcode: String) async {
        if let known = model.data.knownFoods.first(where: { $0.barcode == barcode }) {
            amountRequest = AmountRequest(food: known, origin: .barcode)
            camera.resetBarcode()
            return
        }
        lookupMessage = "Suche Produkt …"
        do {
            let food = try await lookup.product(barcode: barcode)
            lookupMessage = nil
            amountRequest = AmountRequest(food: food, origin: .barcode)
        } catch {
            lookupMessage = (error as? LocalizedError)?.errorDescription ?? "Produkt nicht gefunden."
            try? await Task.sleep(for: .seconds(2.5))
            lookupMessage = nil
        }
        camera.resetBarcode()
    }

    private func openPlateIfNeeded() {
        guard plateAfterSheet else { return }
        plateAfterSheet = false
        flow = .plate
    }

    #if DEBUG
    private func preview() {
        guard flow == nil, let name = UIPreview.name else { return }
        if name.hasPrefix("photo") { flow = .analyze(.photo(DemoData.previewPhoto("🍳"))) }
        if name.hasPrefix("text") { flow = .analyze(.text(DemoData.previewSpoken)) }
        if name == "capture-recording" { speech.preview(transcript: DemoData.previewSpoken, listening: true) }
    }
    #endif
}

/// Simulator / no permission: a calm placeholder instead of a black hole.
struct CameraPlaceholder: View {
    let status: CameraController.Status
    let mode: CaptureMode
    let allow: () -> Void
    let pickPhoto: () -> Void

    private var title: String {
        switch status {
        case .notAsked: "Darf die App die Kamera nutzen?"
        case .denied: "Kamera nicht erlaubt"
        case .unavailable: "Keine Kamera verfügbar"
        default: "Kamera startet …"
        }
    }

    private var message: String {
        switch status {
        case .notAsked: "Zum Fotografieren und Scannen. Dein iPhone fragt dich einmal danach."
        case .denied where mode == .barcode: "Erlaube sie in den Einstellungen – oder tippe unten auf Barcode und gib die Nummer ein."
        case .denied: "Erlaube sie in den Einstellungen – oder nimm ein Foto aus der Mediathek."
        case .unavailable where mode == .barcode: "Tippe unten auf Barcode und gib die Nummer ein."
        case .unavailable: "Nimm ein Foto aus der Mediathek, such dein Essen oder sprich es ein."
        default: "Gleich siehst du hier dein Essen."
        }
    }

    var body: some View {
        ZStack {
            Theme.cameraBackground.ignoresSafeArea()
            if mode == .photo || mode == .barcode {
                VStack(spacing: 14) {
                    Text("🥗").font(.system(size: 84))
                    Text(title).font(.headline).foregroundStyle(.white)
                    Text(message)
                        .font(.subheadline).foregroundStyle(.white.opacity(0.7)).multilineTextAlignment(.center)
                    if status == .notAsked { Button("Kamera erlauben", action: allow).buttonStyle(.chunky(.primary)) }
                    if mode == .photo {
                        Button("Foto aus Mediathek", action: pickPhoto).buttonStyle(.chunky(.glass))
                    }
                    if status == .denied, let url = URL(string: UIApplication.openSettingsURLString) {
                        Link("Einstellungen öffnen", destination: url).font(.subheadline.weight(.bold)).foregroundStyle(Theme.accent)
                    }
                }
                .padding(40)
                .offset(y: -60)
            }
        }
    }
}
