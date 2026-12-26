import SwiftUI
import InstanTrackKit

/// "Sprechen": hold the microphone, talk, let go – the text goes straight to the recognition. While it records, a red bar
/// runs and everything said stands here. Typing is always possible.
struct VoicePanel: View {
    let speech: SpeechTranscriber
    /// What was said last, in case the result was closed by mistake.
    let lastText: String
    /// Why nothing happened ("Halte das Mikrofon gedrückt …").
    let hint: String?
    var typing: FocusState<Bool>.Binding
    let submit: (String) -> Void

    @State private var typed = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            switch speech.state {
            case .listening, .finishing: recording
            default: ready
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 26, style: .continuous).fill(.white.opacity(0.07))
                .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous)
                    .strokeBorder(speech.isListening ? Theme.negative : .white.opacity(0.12), lineWidth: speech.isListening ? 3 : 2))
                .onTapGesture { typing.wrappedValue = false }
        }
        .padding(.horizontal, 14)
        .foregroundStyle(.white)
        .animation(Theme.Motion.standard, value: speech.state)
    }

    // MARK: Before

    @ViewBuilder
    private var ready: some View {
        Text("Erzähl, was du gegessen hast").font(.title2.weight(.heavy)).fixedSize(horizontal: false, vertical: true)
        if !typing.wrappedValue {
            Text("„Zwei Scheiben Vollkornbrot mit Frischkäse, ein Ei und einen Cappuccino.“")
                .font(.body.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
            Text("Pausen sind kein Problem, du kannst auch den ganzen Tag am Stück erzählen.")
                .font(.subheadline).foregroundStyle(.white.opacity(0.6))
        }
        if case .denied = speech.state {
            VStack(alignment: .leading, spacing: 6) {
                Text("Mikrofon oder Spracherkennung ist nicht erlaubt. Tipp dein Essen ein oder erlaube es in den Einstellungen.")
                if let url = URL(string: UIApplication.openSettingsURLString) { Link("Einstellungen öffnen", destination: url).fontWeight(.bold) }
            }
            .font(.subheadline)
        } else if case .unavailable(let reason) = speech.state {
            Text(reason).font(.subheadline.weight(.semibold))
        }
        if !lastText.isEmpty, !typing.wrappedValue {
            VStack(alignment: .leading, spacing: 10) {
                Text("Zuletzt gesagt").font(.caption.weight(.heavy)).foregroundStyle(.white.opacity(0.6))
                Text(lastText).font(.subheadline).lineLimit(3)
                Button("Nochmal auswerten") { submit(lastText) }.buttonStyle(.chunky(.glass))
            }
        }
        HStack(alignment: .bottom, spacing: 10) {
            TextField("Lieber tippen", text: $typed, axis: .vertical)
                .lineLimit(1...5)
                .focused(typing)
                .padding(.horizontal, 14).padding(.vertical, 13)
                .background(RoundedRectangle(cornerRadius: 16).fill(.white.opacity(0.14)))
            if !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button { typing.wrappedValue = false; submit(typed); typed = "" } label: {
                    Image(systemName: "arrow.up").font(.headline.weight(.heavy)).frame(width: 24)
                }
                .buttonStyle(.chunky(.primary))
                .accessibilityLabel("Auswerten")
            }
        }
        Spacer(minLength: 0)
        if !typing.wrappedValue {
            VStack(spacing: 4) {
                Text(hint ?? (speech.state == .requesting ? "Mikrofon startet …" : "Mikrofon gedrückt halten und sprechen"))
                    .font(.headline).multilineTextAlignment(.center)
                    .foregroundStyle(hint == nil ? .white : Theme.gold)
                Image(systemName: "chevron.down").font(.headline.weight(.heavy)).foregroundStyle(.white.opacity(0.6))
            }
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: While

    @ViewBuilder
    private var recording: some View {
        HStack(spacing: 10) {
            if speech.isListening {
                RecordingDot()
                Text("Aufnahme läuft").font(.headline.weight(.heavy))
                Spacer()
                if let start = speech.startedAt {
                    Text(timerInterval: start...start.addingTimeInterval(3600), countsDown: false)
                        .font(.headline.weight(.heavy)).monospacedDigit().multilineTextAlignment(.trailing)
                }
            } else {
                ProgressView().tint(.white)
                Text("Ich schreibe die letzten Wörter …").font(.headline.weight(.heavy))
            }
        }
        LevelBars(levels: speech.levels, color: speech.isListening ? Theme.negative : .white.opacity(0.4))
        ScrollView {
            Text(speech.transcript.isEmpty ? "Sprich jetzt …" : speech.transcript)
                .font(.title3.weight(.semibold))
                .foregroundStyle(speech.transcript.isEmpty ? .white.opacity(0.5) : .white)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        // The newest words stay visible, the beginning is a scroll away – nothing disappears.
        .defaultScrollAnchor(.bottom, for: .sizeChanges)
        if speech.isListening {
            Text("Loslassen, wenn du fertig bist").font(.headline).frame(maxWidth: .infinity)
        }
    }
}

/// The blinking red dot of every recorder.
private struct RecordingDot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dimmed = false

    var body: some View {
        Circle().fill(Theme.negative).frame(width: 14, height: 14)
            .opacity(dimmed ? 0.25 : 1)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.6).repeatForever(autoreverses: true), value: dimmed)
            .onAppear { dimmed = !reduceMotion }
            .accessibilityHidden(true)
    }
}

/// The running bar: new sound comes in on the right and moves left.
struct LevelBars: View {
    let levels: [Double]
    var color: Color = Theme.accent

    var body: some View {
        HStack(alignment: .center, spacing: 3) {
            ForEach(Array(levels.enumerated()), id: \.offset) { _, level in
                Capsule().fill(color).frame(maxWidth: .infinity).frame(height: 5 + 39 * level)
            }
        }
        .frame(height: 44)
        .animation(.linear(duration: 0.08), value: levels)
        .accessibilityHidden(true)
    }
}
