import SwiftUI
import InstanTrackKit

/// "Sprechen": the shutter is the microphone; every word lands here; "Auswerten" → summary → "Weiter".
/// Typing works too (text → kcal). The mic only stops by hand.
struct VoicePanel: View {
    @Environment(AppModel.self) private var model
    let speech: SpeechTranscriber
    let accept: ([LoggedFood]) -> Void

    @State private var typed = ""
    @State private var results: [LoggedFood]?
    @State private var unmatched: [String] = []
    @State private var working = false
    @State private var usedAI = false
    @FocusState private var typing: Bool
    private let ai = AppleFoodAI()

    private var text: String {
        let spoken = speech.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        let written = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        return [spoken, written].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let results {
                summary(results)
            } else {
                transcriptView
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.black.opacity(0.55)))
        .padding(.horizontal, 14)
        .foregroundStyle(.white)
        .onAppear {
            #if DEBUG
            if UIPreview.name == "capture-voice" { speech.preview(transcript: "Zwei Scheiben Vollkornbrot mit Frischkäse, ein Ei und einen Cappuccino") }
            #endif
        }
    }

    private var transcriptView: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(speech.isListening ? "Ich höre zu …" : "Sag einfach, was du gegessen hast", systemImage: "waveform")
                    .font(.headline)
                Spacer()
                if !text.isEmpty {
                    Button("Löschen") { speech.reset(); typed = "" }.font(.subheadline.weight(.bold)).foregroundStyle(.white.opacity(0.75))
                }
            }
            if speech.isListening { LevelBars(levels: speech.levels) }
            ScrollView {
                Text(speech.transcript.isEmpty ? "z. B. „Zwei Scheiben Vollkornbrot mit Frischkäse, ein Ei und ein Cappuccino“" : speech.transcript)
                    .font(.title3.weight(.semibold))
                    .foregroundStyle(speech.transcript.isEmpty ? .white.opacity(0.5) : .white)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if case .denied = speech.state {
                Text("Mikrofon oder Spracherkennung ist nicht erlaubt – tipp dein Essen einfach ein.").font(.footnote).foregroundStyle(.white.opacity(0.75))
            } else if case .unavailable(let reason) = speech.state {
                Text(reason).font(.footnote).foregroundStyle(.white.opacity(0.75))
            }
            TextField("…oder tippen", text: $typed, axis: .vertical)
                .lineLimit(1...3)
                .focused($typing)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.14)))
                .submitLabel(.done)
            Button(working ? "Werte aus …" : "Auswerten") { Task { await evaluate() } }
                .buttonStyle(.primary)
                .disabled(text.isEmpty || working)
        }
    }

    private func summary(_ items: [LoggedFood]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Das habe ich verstanden").font(.headline)
                Spacer()
                SourceTag(text: usedAI ? "KI auf dem iPhone" : "erkannt auf dem iPhone", color: .white)
            }
            ScrollView {
                VStack(spacing: 8) {
                    ForEach(items) { item in
                        HStack(spacing: 10) {
                            Text(item.food.emoji).font(.title2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(item.food.name).font(.headline)
                                Text(item.amountText).font(.caption).foregroundStyle(.white.opacity(0.7))
                            }
                            Spacer()
                            Text(item.nutrients.kcal.map { "\($0.kcalText) kcal" } ?? "? kcal").font(.subheadline.weight(.heavy)).monospacedDigit()
                        }
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 14).fill(.white.opacity(0.1)))
                    }
                    ForEach(unmatched, id: \.self) { piece in
                        Label("„\(piece)“ nicht gefunden – im nächsten Schritt hinzufügen", systemImage: "questionmark.circle")
                            .font(.footnote).foregroundStyle(.white.opacity(0.75)).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            HStack(spacing: 10) {
                Button("Zurück") { results = nil }.buttonStyle(.chunky(.glass, size: .large, fullWidth: false))
                Button("Weiter") {
                    accept(items)
                    results = nil
                    speech.reset()
                    typed = ""
                }
                .buttonStyle(.primary)
                .disabled(items.isEmpty)
            }
        }
    }

    private func evaluate() async {
        speech.stop()
        typing = false
        working = true
        defer { working = false }
        let input = text
        if ai.availability.isReady, let recognized = try? await ai.recognize(text: input) {
            usedAI = true
            unmatched = []
            results = FoodResolver.resolve(recognized, known: model.data.knownFoods, origin: .voice)
            return
        }
        usedAI = false
        let parsed = FoodTextParser.parse(input, library: FoodLibrary.foods + model.data.knownFoods)
        unmatched = parsed.filter { $0.food == nil }.map(\.query)
        results = FoodResolver.resolve(parsed, origin: .voice)
    }
}

struct LevelBars: View {
    let levels: [Double]

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                Capsule().fill(Theme.accent).frame(width: 4, height: 6 + 28 * level)
            }
        }
        .frame(height: 36)
        .animation(.linear(duration: 0.08), value: levels)
        .accessibilityHidden(true)
    }
}
