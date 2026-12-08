import PhotosUI
import SwiftUI
import InstanTrackKit

/// What opens the amount sheet.
struct AmountRequest: Identifiable {
    let id = UUID()
    var food: FoodItem
    var origin: CaptureOrigin
}

struct PhotoJob: Identifiable {
    let id = UUID()
    var image: UIImage
}

/// Home: the big camera with the lens row. Photo · Barcode · Sprechen · Suchen → amount → review.
struct CaptureView: View {
    @Environment(AppModel.self) private var model
    @State private var camera = CameraController()
    @State private var speech = SpeechTranscriber()
    @State private var mode: CaptureMode = {
        switch UIPreview.name {
        case "capture-barcode": .barcode
        case "capture-voice": .voice
        case "capture-search": .search
        default: .photo
        }
    }()
    @State private var photoJob: PhotoJob?
    @State private var amountRequest: AmountRequest?
    @State private var showReview = UIPreview.name == "review"
    @State private var reviewAfterSheet = false
    @State private var showProfile = UIPreview.name == "profile"
    @State private var showPicker = false
    @State private var pickedItem: PhotosPickerItem?
    @State private var lookupMessage: String?
    @State private var manualBarcode = ""
    @State private var showBarcodeEntry = false
    private let lookup: ProductLookup = OpenFoodFactsClient()

    var body: some View {
        @Bindable var model = model
        ZStack {
            cameraLayer
            modeLayer
            VStack(spacing: 0) {
                topBar
                Spacer()
                bottomBar
            }
        }
        .background(Theme.cameraBackground)
        .preferredColorScheme(.dark)
        .task { await updateCamera() }
        .onChange(of: mode) { _, _ in Task { await updateCamera() } }
        .onChange(of: camera.flashOn) { _, _ in camera.applyTorch() }
        .onChange(of: camera.lastBarcode) { _, code in if let code { Task { await lookUp(barcode: code) } } }
        .onDisappear { camera.stop(); speech.stop() }
        .photosPicker(isPresented: $showPicker, selection: $pickedItem, matching: .images)
        .onChange(of: pickedItem) { _, item in Task { await load(item) } }
        .fullScreenCover(item: $photoJob) { job in
            PhotoAnalysisView(image: job.image, switchMode: { mode = $0 }) { reviewAfterSheet = true }
        }
        .sheet(item: $amountRequest, onDismiss: openReviewIfNeeded) { request in
            AmountSheet(food: request.food, origin: request.origin) { item in
                model.addToDraft([item])
                reviewAfterSheet = true
            }
        }
        .fullScreenCover(isPresented: $showReview) { ReviewView() }
        .sheet(isPresented: $showProfile) { ProfileSheet() }
        .alert("Barcode eingeben", isPresented: $showBarcodeEntry) {
            TextField("EAN, z. B. 4006381333931", text: $manualBarcode).keyboardType(.numberPad)
            Button("Suchen") { let code = manualBarcode; manualBarcode = ""; Task { await lookUp(barcode: code) } }
            Button("Abbrechen", role: .cancel) {}
        }
        .onChange(of: photoJob == nil) { _, closed in if closed { openReviewIfNeeded() } }
    }

    // MARK: Layers

    @ViewBuilder
    private var cameraLayer: some View {
        if camera.status == .running {
            CameraPreview(session: camera.session).ignoresSafeArea()
        } else {
            CameraPlaceholder(status: camera.status, mode: mode) { showPicker = true }
        }
    }

    @ViewBuilder
    private var modeLayer: some View {
        switch mode {
        case .photo: EmptyView()
        case .barcode:
            VStack(spacing: 16) {
                BarcodeFrame()
                Text(lookupMessage ?? mode.hint)
                    .font(.subheadline.weight(.bold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .background(Capsule().fill(.black.opacity(0.45)))
            }
        case .voice:
            VoicePanel(speech: speech) { items in
                model.addToDraft(items)
                showReview = true
            }
            .padding(.top, 70)
            .padding(.bottom, 190)
        case .search:
            SearchPanel(lookup: lookup) { food in amountRequest = AmountRequest(food: food, origin: .search) }
                .padding(.top, 70)
                .padding(.bottom, 190)
        }
    }

    private var topBar: some View {
        HStack(alignment: .top) {
            Button { showProfile = true } label: {
                Image(systemName: "person.crop.circle.fill").font(.system(size: 22, weight: .bold)).frame(width: 46, height: 46)
            }
            .buttonStyle(.chunky(.glass))
            .accessibilityLabel("Profil und Ziele")

            if model.diaryStreak > 0 {
                Label("\(model.diaryStreak)", systemImage: "flame.fill")
                    .font(.subheadline.weight(.heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 12).frame(height: 42)
                    .background(Capsule().fill(.black.opacity(0.4)))
                    .accessibilityLabel("Tagebuch-Serie: \(model.diaryStreak) Tage")
            }
            Spacer()
            VStack(spacing: 10) {
                if mode == .photo || mode == .barcode {
                    Button { camera.flashOn.toggle() } label: {
                        Image(systemName: camera.flashOn ? "bolt.fill" : "bolt.slash.fill")
                            .font(.system(size: 19, weight: .bold)).frame(width: 46, height: 46)
                            .foregroundStyle(camera.flashOn ? Theme.gold : .white)
                    }
                    .buttonStyle(.chunky(.glass))
                    .accessibilityLabel(camera.flashOn ? "Blitz aus" : "Blitz an")
                }

                Menu {
                    Picker("Modus", selection: $mode) {
                        ForEach(CaptureMode.allCases) { option in Label(option.title, systemImage: option.symbol).tag(option) }
                    }
                    Divider()
                    Button { showPicker = true } label: { Label("Foto aus Mediathek", systemImage: "photo.on.rectangle") }
                } label: {
                    Image(systemName: "line.3.horizontal").font(.system(size: 19, weight: .bold)).frame(width: 46, height: 46)
                        .chunky(.glass, corner: 16)
                }
                .accessibilityLabel("Modus wählen")

                if mode == .photo {
                    Button { showPicker = true } label: {
                        Image(systemName: "photo.on.rectangle").font(.system(size: 18, weight: .bold)).frame(width: 46, height: 46)
                    }
                    .buttonStyle(.chunky(.glass))
                    .accessibilityLabel("Foto aus Mediathek")
                }
            }
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 16)
        .padding(.top, 6)
    }

    private var bottomBar: some View {
        @Bindable var model = model
        return VStack(spacing: 10) {
            if !model.draft.isEmpty {
                Button { showReview = true } label: {
                    HStack(spacing: 8) {
                        Text(model.draft.prefix(4).map(\.food.emoji).joined())
                        Text("\(model.draft.count) auf dem Teller · \((model.draftNutrients.kcal ?? 0).kcalText) kcal")
                        Image(systemName: "chevron.right")
                    }
                    .font(.subheadline.weight(.heavy))
                    .padding(.horizontal, 16).frame(minHeight: 40)
                }
                .buttonStyle(.chunky(.primary))
                .transition(.scale.combined(with: .opacity))
            }
            Text(mode.title.uppercased())
                .font(.caption.weight(.heavy)).tracking(1.2).foregroundStyle(.white.opacity(0.85))
                .padding(.bottom, 10)
            ModeCarousel(mode: $mode, isListening: speech.isListening, shutter: shutter)
            MainTabBar(tab: $model.tab, dark: true)
        }
        .padding(.bottom, 2)
        .animation(Theme.Motion.standard, value: model.draft.count)
    }

    // MARK: Actions

    private func shutter() {
        switch mode {
        case .photo:
            if camera.status == .running {
                Task { if let image = await camera.capturePhoto() { photoJob = PhotoJob(image: image) } }
            } else {
                showPicker = true
            }
        case .barcode:
            showBarcodeEntry = true
        case .voice:
            if speech.isListening { speech.stop() } else { Task { await speech.start() } }
        case .search:
            break
        }
    }

    private func updateCamera() async {
        camera.scansBarcodes = mode == .barcode
        camera.applyTorch()
        if mode == .photo || mode == .barcode {
            await camera.start()
        } else {
            camera.stop()
        }
        if mode != .voice { speech.stop() }
    }

    private func load(_ item: PhotosPickerItem?) async {
        guard let item, let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
        pickedItem = nil
        photoJob = PhotoJob(image: image)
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

    private func openReviewIfNeeded() {
        guard reviewAfterSheet else { return }
        reviewAfterSheet = false
        showReview = true
    }
}

/// Simulator / no permission: a calm placeholder instead of a black hole.
struct CameraPlaceholder: View {
    let status: CameraController.Status
    let mode: CaptureMode
    let pickPhoto: () -> Void

    private var title: String {
        switch status {
        case .denied: "Kamera nicht erlaubt"
        case .unavailable: "Keine Kamera verfügbar"
        default: "Kamera startet …"
        }
    }

    private var message: String {
        switch status {
        case .denied: "Erlaube sie in den Einstellungen – oder nimm ein Foto aus der Mediathek."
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
